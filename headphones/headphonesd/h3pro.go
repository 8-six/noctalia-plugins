package main

import (
	"context"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"
)

const (
	h3ProName = "QCY H3 Pro"
	// h3ProProduct is what the headphones say they are: the maker and the model.
	h3ProProduct = "1c524177"

	h3ProSerialChannel = 1
	h3ProService       = 0xA002
	h3ProWriter        = 0x0001
	h3ProNotifier      = 0x0002
	h3ProCompany       = 0x521C

	h3ProReplyTimeout = 2 * time.Second
	h3ProTries        = 3

	opcodeTarget = 0x03
	opcodeSet    = 0xC0
	opcodeGet    = 0xC1
	opcodeReread = 0xC4
	opcodeCustom = 0xFF

	nativeBattery = 0
	nativeKeys    = 2
	nativeGame    = 5
	nativeBalance = 12

	targetFirmware = 0x05
	targetProduct  = 0x0A

	gameOn  = 2
	gameOff = 1

	highestBalance     = 100
	longestTimer       = 720
	neverMinutes       = 0xFFFF
	noFunction         = 0x7F
	noiseLevels        = 3
	noiseValueSize     = 3
	timerValueSize     = 4
	minutesSize        = 2
	keyRecordSize      = 3
	replyHeaderSize    = 2
	commandsBufferSize = 8
)

type keySlot struct {
	button byte
	action byte
}

func h3ProFeatures() features {
	return features{
		Scenes: map[string]int{
			"adaptive": 0, "noise": noiseLevels, "travel": noiseLevels, "indoor": noiseLevels, "wind": 0,
		},
		Equalizer: h3ProEqualizer(),
		Keys: []string{
			"minus_tap", "plus_tap", "minus_hold", "plus_hold",
			"multi_tap", "multi_double", "multi_triple", "multi_quadruple", "multi_hold",
		},
		Functions:     functionNames(),
		Languages:     []string{"en", "zh"},
		PromptVolumes: []int{3, 5, 8},
		IdlePowerOff:  []int{0, 5, 10, 30, 60},
		TimerLimit:    longestTimer,
	}
}

func h3ProKeys() map[string]keySlot {
	return map[string]keySlot{
		"minus_tap": {3, 1}, "plus_tap": {5, 1}, "minus_hold": {3, 5}, "plus_hold": {5, 5},
		"multi_tap": {7, 1}, "multi_double": {7, 2}, "multi_triple": {7, 3}, "multi_quadruple": {7, 4}, "multi_hold": {7, 5},
	}
}

func h3ProScenes() map[string]byte {
	return map[string]byte{"adaptive": 5, "noise": 1, "travel": 2, "indoor": 3, "wind": 4}
}

func h3ProLanguages() map[string]string {
	return map[string]string{"en": "JL00", "zh": "JL01"}
}

// h3Pro is an open session with a QCY H3 Pro, whose JieLi chip takes the same frames over any serial port.
type h3Pro struct {
	port     serialPort
	shared   sharedState
	commands chan frame

	// turn is held from a command to its answer.
	turn   sync.Mutex
	serial byte

	mutex   sync.Mutex
	pending *pendingReply
}

type pendingReply struct {
	opcode byte
	serial byte
	data   chan []byte
}

// openH3Pro tries the real serial port first. It shares the radio link of the audio, while GATT adds a second one,
// during which an owner heard crackling.
func openH3Pro(ctx context.Context, client *bluez, audio dbus.ObjectPath, onChange func()) (headset, error) {
	address := property[string](client.get(audio, deviceInterface), "Address")

	radio, err := openRadioPort(ctx, address, h3ProSerialChannel)
	if err == nil {
		var session *h3Pro

		session, err = startH3Pro(ctx, radio, onChange)
		if err == nil {
			return session, nil
		}
	}

	if errors.Is(err, errWrongModel) || ctx.Err() != nil {
		return nil, err
	}

	slog.InfoContext(ctx, "no serial port, trying GATT", "error", err)

	link, err := openGATT(ctx, client, audio, gattTarget{service: h3ProService, company: h3ProCompany, name: h3ProName})
	if err != nil {
		return nil, err
	}

	port, err := openGATTPort(ctx, link, h3ProWriter, h3ProNotifier)
	if err != nil {
		link.close() //nolint:contextcheck // It cleans up after a cancellation too.

		return nil, err
	}

	return startH3Pro(ctx, port, onChange)
}

// startH3Pro introduces the computer. Before that the headphones answer nothing else.
func startH3Pro(ctx context.Context, port serialPort, onChange func()) (*h3Pro, error) {
	session := &h3Pro{
		port:     port,
		shared:   sharedState{onChange: onChange},
		commands: make(chan frame, commandsBufferSize),
	}

	go session.listen()
	go session.attend(context.WithoutCancel(ctx))

	err := session.greet(ctx)
	if err != nil {
		port.close()

		return nil, err
	}

	return session, nil
}

func (session *h3Pro) greet(ctx context.Context) error {
	reply, err := session.ask(ctx, opcodeTarget, everything(0))
	if err != nil {
		return err
	}

	var product, firmware string

	for _, record := range decodeNative(reply) {
		switch record.id {
		case targetProduct:
			product = hex.EncodeToString(record.value)
		case targetFirmware:
			firmware = strings.Join(strings.Split(hex.EncodeToString(record.value), ""), ".")
		default:
		}
	}

	if !strings.HasPrefix(product, h3ProProduct) {
		return fmt.Errorf("%w: product %q", errWrongModel, product)
	}

	session.shared.update(func(current *state) { current.Firmware = firmware })

	return nil
}

// everything is the mask that asks for all the records.
func everything(rest ...byte) []byte {
	return append([]byte{0xFF, 0xFF, 0xFF, 0xFF}, rest...)
}

func (session *h3Pro) done() <-chan struct{} {
	return session.port.done()
}

func (session *h3Pro) close() {
	session.port.close()
}

func (session *h3Pro) describe() (state, []string) {
	current := session.shared.get()
	restarting := []string{keyLDAC, keyTwoDevices, keySpatial}

	if current.Spatial != nil && *current.Spatial {
		restarting = append(restarting, keyEqualizer)
	}

	return current, restarting
}

func (session *h3Pro) load(ctx context.Context) error {
	err := session.readNative(ctx)
	if err != nil {
		return err
	}

	for _, setting := range []byte{
		itemNoise, itemEqualizer, itemLDAC, itemTwoDevices, itemSpatial,
		itemPromptVolume, itemIdlePowerOff, itemPowerOffTimer, itemLanguage,
	} {
		err = session.readItem(ctx, setting)
		if errors.Is(err, errSilent) {
			slog.InfoContext(ctx, "the headphones do not have an item", "id", setting)

			continue
		}

		if err != nil {
			return err
		}
	}

	return nil
}

func (session *h3Pro) refresh(ctx context.Context) error {
	err := session.readNative(ctx)
	if err != nil {
		return err
	}

	if running := session.shared.get().Timer; running != nil && running.Minutes > 0 {
		return session.readItem(ctx, itemPowerOffTimer)
	}

	return nil
}

func (session *h3Pro) apply(ctx context.Context, key string, value json.RawMessage) error {
	switch key {
	case keyEqualizer:
		return session.applyEqualizer(ctx, value)
	case keySpatial, keyLDAC, keyTwoDevices:
		return session.applyRestarting(ctx, key, value)
	case keyGame, "balance", "key":
		record, err := encodeNative(key, value)
		if err != nil {
			return err
		}

		_, err = session.ask(ctx, opcodeSet, append([]byte{byte(len(record.value) + 1), record.id}, record.value...))
		if err != nil {
			return err
		}

		return session.readNative(ctx)
	default:
		setting, err := encodeSetting(key, value)
		if err != nil {
			return err
		}

		return session.writeItem(ctx, setting)
	}
}

func encodeNative(key string, value json.RawMessage) (item, error) {
	switch key {
	case keyGame:
		isOn, err := decodeValue[bool](value)

		return item{id: nativeGame, value: encodeSwitch(isOn, gameOn, gameOff)}, err
	case "balance":
		balance, err := decodeNumber(value, highestBalance)

		return item{id: nativeBalance, value: []byte{byte(balance)}}, err
	default:
		return encodeH3ProKey(value)
	}
}

func encodeH3ProKey(value json.RawMessage) (item, error) {
	assignment, err := decodeValue[keyAssignment](value)
	if err != nil {
		return item{}, err
	}

	slot, err := choose(h3ProKeys(), assignment.Slot)
	if err != nil {
		return item{}, err
	}

	function, err := choose(keyFunctions(), assignment.Function)
	if err != nil {
		return item{}, err
	}

	if function == 0 {
		function = noFunction
	}

	return item{id: nativeKeys, value: []byte{slot.button, slot.action, function}}, nil
}

func encodeSetting(key string, value json.RawMessage) (item, error) {
	switch key {
	case keyNoise:
		return encodeH3ProNoise(value)
	case "prompt_volume":
		volume, err := decodeChoice(map[int]byte{3: 3, 5: 5, 8: 8}, value)

		return item{id: itemPromptVolume, value: []byte{volume, 0}}, err
	case "idle_power_off":
		minutes, err := decodeChoice(map[int]uint16{0: neverMinutes, 5: 5, 10: 10, 30: 30, 60: 60}, value)

		return item{id: itemIdlePowerOff, value: binary.LittleEndian.AppendUint16(nil, minutes)}, err
	case "timer":
		minutes, err := decodeNumber(value, longestTimer)
		if minutes == 0 {
			minutes = neverMinutes
		}

		encoded := binary.LittleEndian.AppendUint16(nil, uint16(minutes))

		return item{id: itemPowerOffTimer, value: append(encoded, 0, 0)}, err
	case "language":
		language, err := decodeChoice(h3ProLanguages(), value)

		return item{id: itemLanguage, value: []byte(language)}, err
	default:
		return item{}, fmt.Errorf("%w: setting %q", errRefused, key)
	}
}

func encodeH3ProNoise(value json.RawMessage) (item, error) {
	requested, err := decodeValue[noise](value)
	if err != nil {
		return item{}, err
	}

	encoded, err := choose(fullNoiseValues(), requested.Mode)
	if err != nil || requested.Mode != modeANC || requested.Scene == "" {
		return item{id: itemNoise, value: encoded}, err
	}

	scene, err := choose(h3ProScenes(), requested.Scene)
	if err != nil {
		return item{}, err
	}

	levels := h3ProFeatures().Scenes[requested.Scene]
	if requested.Level < 0 || requested.Level >= max(1, levels) {
		return item{}, fmt.Errorf("%w: level %d", errRefused, requested.Level)
	}

	return item{id: itemNoise, value: []byte{encoded[0], scene, byte(requested.Level)}}, nil
}

// fullNoiseValues returns the values of the noise item that has scenes. Noise cancelling is adaptive.
func fullNoiseValues() map[string][]byte {
	return map[string][]byte{modeANC: {1, 5, 0}, modeOff: {2, 0, 0}, modeTransparency: {3, 1, 4}}
}

func (session *h3Pro) applyEqualizer(ctx context.Context, value json.RawMessage) error {
	requested, err := decodeValue[curve](value)
	if err != nil {
		return err
	}

	err = h3ProEqualizer().check(requested)
	if err != nil {
		return err
	}

	setting := item{id: itemEqualizer, value: encodeH3ProCurve(requested)}

	if spatial := session.shared.get().Spatial; spatial != nil && *spatial {
		return session.writeRestarting(ctx, setting)
	}

	return session.writeItem(ctx, setting)
}

func (session *h3Pro) applyRestarting(ctx context.Context, key string, value json.RawMessage) error {
	isOn, err := decodeValue[bool](value)
	if err != nil {
		return err
	}

	encoded := encodeSwitch(isOn, 1, 0)

	switch key {
	case keyLDAC:
		return session.writeRestarting(ctx, item{id: itemLDAC, value: encoded})
	case keyTwoDevices:
		return session.writeRestarting(ctx, item{id: itemTwoDevices, value: encoded})
	default:
		name := defaultPreset
		if isOn {
			name = spatialPreset
		}

		return session.writeRestarting(ctx, item{id: itemEqualizer, value: encodeH3ProCurve(curve{Preset: name})})
	}
}

// writeRestarting sends a setting once. The headphones may restart before they answer, and the next session reads the
// result.
func (session *h3Pro) writeRestarting(ctx context.Context, setting item) error {
	_, err := session.askOnce(ctx, opcodeCustom, setting.encode())
	if errors.Is(err, errSilent) || errors.Is(err, errClosed) {
		return nil
	}

	return err
}

func (session *h3Pro) writeItem(ctx context.Context, setting item) error {
	_, err := session.ask(ctx, opcodeCustom, setting.encode())
	if err != nil {
		return err
	}

	// The headphones accept values that they then ignore.
	return session.readItem(ctx, setting.id)
}

func (session *h3Pro) readItem(ctx context.Context, id byte) error {
	reply, err := session.ask(ctx, opcodeCustom, item{id: itemRequest, value: []byte{id}}.encode())
	if err != nil {
		return err
	}

	session.takeItems(reply)

	return nil
}

func (session *h3Pro) readNative(ctx context.Context) error {
	reply, err := session.ask(ctx, opcodeGet, everything())
	if err != nil {
		return err
	}

	session.shared.update(func(current *state) {
		for _, record := range decodeNative(reply) {
			current.takeNative(record)
		}
	})

	return nil
}

// ask sends a command until it is answered, and returns the data of the answer.
func (session *h3Pro) ask(ctx context.Context, opcode byte, parameters []byte) ([]byte, error) {
	var err error

	for range h3ProTries {
		var reply []byte

		reply, err = session.askOnce(ctx, opcode, parameters)
		if !errors.Is(err, errSilent) {
			return reply, err
		}
	}

	return nil, err
}

func (session *h3Pro) askOnce(ctx context.Context, opcode byte, parameters []byte) ([]byte, error) {
	session.turn.Lock()
	defer session.turn.Unlock()

	session.serial++

	reply := make(chan []byte, 1)
	session.expect(&pendingReply{opcode: opcode, serial: session.serial, data: reply})

	defer session.expect(nil)

	command := frame{
		flags:   flagCommand | flagWantsReply,
		opcode:  opcode,
		payload: append([]byte{session.serial}, parameters...),
	}

	err := session.port.write(ctx, command.encode())
	if err != nil {
		return nil, err
	}

	select {
	case data := <-reply:
		return data, nil
	case <-session.done():
		return nil, errClosed
	case <-ctx.Done():
		return nil, ctx.Err() //nolint:wrapcheck // The caller knows why it stopped.
	case <-time.After(h3ProReplyTimeout):
		return nil, fmt.Errorf("%w: command %02x", errSilent, opcode)
	}
}

func (session *h3Pro) expect(reply *pendingReply) {
	session.mutex.Lock()
	defer session.mutex.Unlock()

	session.pending = reply
}

func (session *h3Pro) listen() {
	var decoder frameDecoder

	for {
		select {
		case <-session.done():
			return
		case data := <-session.port.incoming():
			for _, message := range decoder.feed(data) {
				session.handle(message)
			}
		}
	}
}

func (session *h3Pro) handle(message frame) {
	if !message.isCommand() {
		session.handleReply(message)

		return
	}

	if message.opcode == opcodeCustom && len(message.payload) > 0 {
		session.takeItems(message.payload[1:])
	}

	if message.wantsReply() && len(message.payload) > 0 {
		select {
		case session.commands <- message:
		default: // They repeat it.
		}
	}
}

func (session *h3Pro) handleReply(message frame) {
	session.mutex.Lock()
	defer session.mutex.Unlock()

	if session.pending == nil || len(message.payload) < replyHeaderSize ||
		message.opcode != session.pending.opcode || message.payload[1] != session.pending.serial {
		return
	}

	session.pending.data <- message.payload[replyHeaderSize:]

	session.pending = nil
}

// attend answers the commands of the headphones, which they repeat until then.
func (session *h3Pro) attend(ctx context.Context) {
	for {
		select {
		case <-session.done():
			return
		case command := <-session.commands:
			reply := frame{opcode: command.opcode, payload: []byte{0, command.payload[0]}}

			err := session.port.write(ctx, reply.encode())
			if err == nil && command.opcode == opcodeReread {
				err = session.readNative(ctx)
			}

			if err != nil {
				slog.InfoContext(ctx, "could not attend to the headphones", "error", err)
			}
		}
	}
}

func (session *h3Pro) takeItems(data []byte) {
	session.shared.update(func(current *state) {
		for _, setting := range decodeItems(data) {
			current.takeH3ProItem(setting)
		}
	})
}

// decodeNative reads the records of the native commands: a length, an id and a value.
func decodeNative(data []byte) []item {
	var records []item

	for len(data) > 1 && data[0] > 0 && len(data) > int(data[0]) {
		end := 1 + int(data[0])
		records = append(records, item{id: data[1], value: data[itemHeaderSize:end]})
		data = data[end:]
	}

	return records
}

func (current *state) takeNative(record item) {
	if len(record.value) == 0 {
		return
	}

	first := record.value[0]

	switch record.id {
	case nativeBattery:
		current.Battery = map[string]battery{}
		setBattery(current.Battery, "main", first)
	case nativeKeys:
		current.Keys = decodeH3ProKeys(record.value)
	case nativeGame:
		current.Game = new(first == gameOn)
	case nativeBalance:
		current.Balance = new(int(first))
	default:
	}
}

func decodeH3ProKeys(value []byte) map[string]string {
	keys := map[string]string{}

	for ; len(value) >= keyRecordSize; value = value[keyRecordSize:] {
		code := value[2]
		if code == noFunction {
			code = 0
		}

		slot, isSlot := nameOf(h3ProKeys(), keySlot{button: value[0], action: value[1]})
		function, isFunction := nameOf(keyFunctions(), code)

		if isSlot && isFunction {
			keys[slot] = function
		}
	}

	return keys
}

func (current *state) takeH3ProItem(setting item) {
	first := setting.value[0]

	switch setting.id {
	case itemNoise:
		current.Noise = decodeNoise(setting.value)
	case itemEqualizer:
		if decoded, isKnown := decodeH3ProCurve(setting.value); isKnown {
			current.Equalizer = &decoded
		}
	case itemLDAC:
		current.LDAC = new(first == 1)
	case itemTwoDevices:
		current.TwoDevices = new(first == 1)
	case itemSpatial:
		current.Spatial = new(first == 1)
	case itemPromptVolume:
		current.PromptVolume = new(int(first))
	case itemIdlePowerOff:
		current.IdlePowerOff = new(decodeMinutes(setting.value))
	case itemPowerOffTimer:
		current.Timer = decodeTimer(setting.value)
	case itemLanguage:
		current.Language, _ = nameOf(h3ProLanguages(), string(setting.value))
	default:
	}
}

func decodeNoise(value []byte) *noise {
	if len(value) < noiseValueSize {
		return nil
	}

	for mode, encoded := range fullNoiseValues() {
		if encoded[0] == value[0] && mode != modeANC {
			return &noise{Mode: mode}
		}
	}

	scene, _ := nameOf(h3ProScenes(), value[1])

	return &noise{Mode: modeANC, Scene: scene, Level: int(value[2])}
}

func decodeTimer(value []byte) *timer {
	if len(value) < timerValueSize {
		return nil
	}

	return &timer{Minutes: decodeMinutes(value), Left: decodeMinutes(value[minutesSize:])}
}

func decodeMinutes(value []byte) int {
	if len(value) < minutesSize {
		return 0
	}

	minutes := int(binary.LittleEndian.Uint16(value))
	if minutes == neverMinutes {
		return 0
	}

	return minutes
}
