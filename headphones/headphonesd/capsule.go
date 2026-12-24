package main

import (
	"context"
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
	capsuleName = "SOUNDPEATS Capsule3 Pro+"
	// capsuleFirmware starts the version of the Pro+. The family also has the Capsule3 Pro, tuned differently.
	capsuleFirmware = "SPTS04PRO"
	capsuleFamily   = "SPTS04"

	capsuleService = 0xA001
	capsuleCompany = 0x522C

	capsuleVersion   = 0x0007
	capsuleBattery   = 0x0008
	capsuleCurve     = 0x000B
	capsuleGestures  = 0x000D
	capsuleCommand   = 0x1001
	capsuleSettings  = 0x1002
	capsuleSettle    = 600 * time.Millisecond
	capsuleReadTries = 3

	capsuleOn  = 1
	capsuleOff = 2

	simpleTransparency = 0xA5
	simpleANC          = 0x63

	gestureSize = 2
)

func capsuleFeatures() features {
	return features{
		Scenes:    map[string]int{},
		Equalizer: capsuleEqualizer(),
		Keys: []string{
			"left_tap", "right_tap", "left_double", "right_double",
			"left_triple", "right_triple", "left_hold", "right_hold",
		},
		Functions: functionNames(),
	}
}

func capsuleKeys() map[string]byte {
	return map[string]byte{
		"left_tap": 1, "right_tap": 2, "left_double": 3, "right_double": 4,
		"left_triple": 5, "right_triple": 6, "left_hold": 9, "right_hold": 10,
	}
}

func simpleNoiseValues() map[string][]byte {
	return map[string][]byte{modeANC: {simpleANC}, modeTransparency: {simpleTransparency}, modeOff: {capsuleOff}}
}

// capsule is an open session with a Capsule3 Pro+, over the service that QCY gave it.
type capsule struct {
	*gattLink

	shared sharedState
	// told receives when the earbuds announce settings.
	told chan struct{}

	// turn is held while a setting changes.
	turn sync.Mutex

	mutex sync.Mutex
	// noiseItem is the noise item of the firmware, known once it reports one.
	noiseItem byte
}

func openCapsule(ctx context.Context, client *bluez, audio dbus.ObjectPath, onChange func()) (headset, error) {
	target := gattTarget{service: capsuleService, company: capsuleCompany, name: capsuleName}

	link, err := openGATT(ctx, client, audio, target)
	if err != nil {
		return nil, err
	}

	session := &capsule{
		gattLink:  link,
		shared:    sharedState{onChange: onChange},
		told:      make(chan struct{}, 1),
		noiseItem: itemNoiseSimple,
	}

	err = session.start(ctx)
	if err != nil {
		link.close() //nolint:contextcheck // It cleans up after a cancellation too.

		return nil, err
	}

	return session, nil
}

func (session *capsule) start(ctx context.Context) error {
	content, err := session.read(ctx, capsuleVersion)
	if err != nil {
		return err
	}

	version := strings.Trim(string(content), "\x00")
	if !strings.HasPrefix(version, capsuleFamily) {
		return fmt.Errorf("%w: firmware %q", errWrongModel, version)
	}

	session.shared.update(func(current *state) { current.Firmware = version })

	return errors.Join(
		session.notify(ctx, capsuleSettings, session.takeSettings),
		session.notify(ctx, capsuleBattery, session.takeBattery),
	)
}

// describe says that LDAC and the second device restart the earbuds, as in the other models of QCY.
func (session *capsule) describe() (state, []string) {
	return session.shared.get(), []string{keyLDAC, keyTwoDevices}
}

func (session *capsule) load(ctx context.Context) error {
	session.turn.Lock()
	defer session.turn.Unlock()

	err := session.readStatus(ctx)
	if err != nil {
		return err
	}

	requested := []byte{itemLDAC, itemTwoDevices}
	if session.shared.get().Noise == nil {
		requested = append(requested, itemNoiseSimple, itemNoise)
	}

	for _, id := range requested {
		err = session.request(ctx, id)
		if err != nil {
			return err
		}
	}

	err = session.take(ctx, capsuleGestures, session.takeGestures)
	if err != nil || !strings.HasPrefix(session.shared.get().Firmware, capsuleFirmware) {
		return err
	}

	return session.take(ctx, capsuleCurve, session.takeCurve)
}

func (session *capsule) refresh(ctx context.Context) error {
	session.turn.Lock()
	defer session.turn.Unlock()

	return session.readStatus(ctx)
}

func (session *capsule) readStatus(ctx context.Context) error {
	err := session.take(ctx, capsuleBattery, session.takeBattery)
	if err != nil {
		return err
	}

	return session.take(ctx, capsuleSettings, session.takeSettings)
}

// take reads a characteristic and hands it over. One that cannot be read leaves its settings out.
func (session *capsule) take(ctx context.Context, characteristic uint16, handler func(value []byte)) error {
	if !session.has(characteristic) {
		return nil
	}

	value, err := session.read(ctx, characteristic)
	if errors.Is(err, errClosed) || ctx.Err() != nil {
		return err
	}

	if err != nil {
		slog.WarnContext(ctx, "could not read", "characteristic", characteristic, "error", err)

		return nil
	}

	handler(value)

	return nil
}

func (session *capsule) apply(ctx context.Context, key string, value json.RawMessage) error {
	session.turn.Lock()
	defer session.turn.Unlock()

	switch key {
	case keyNoise:
		return session.applyNoise(ctx, value)
	case keyEqualizer:
		return session.applyEqualizer(ctx, value)
	case "key":
		return session.applyGesture(ctx, value)
	case keyGame, "touch", keyLDAC, keyTwoDevices:
		isOn, err := decodeValue[bool](value)
		if err != nil {
			return err
		}

		return session.applySwitch(ctx, key, isOn)
	default:
		return fmt.Errorf("%w: setting %q", errRefused, key)
	}
}

func (session *capsule) applyNoise(ctx context.Context, value json.RawMessage) error {
	requested, err := decodeValue[noise](value)
	if err != nil {
		return err
	}

	session.mutex.Lock()
	noiseItem := session.noiseItem
	session.mutex.Unlock()

	values := simpleNoiseValues()
	if noiseItem == itemNoise {
		values = fullNoiseValues()
	}

	encoded, err := choose(values, requested.Mode)
	if err != nil {
		return err
	}

	return session.change(ctx, item{id: noiseItem, value: encoded}, func(current state) bool {
		return current.Noise != nil && current.Noise.Mode == requested.Mode
	})
}

func (session *capsule) applySwitch(ctx context.Context, key string, isOn bool) error {
	switch key {
	case keyGame:
		setting := item{id: itemGame, value: encodeSwitch(isOn, capsuleOn, capsuleOff)}

		return session.change(ctx, setting, func(current state) bool {
			return current.Game != nil && *current.Game == isOn
		})
	case "touch":
		// The item says whether touch is off.
		setting := item{id: itemTouchOff, value: encodeSwitch(isOn, capsuleOff, capsuleOn)}

		return session.change(ctx, setting, func(current state) bool {
			return current.Touch != nil && *current.Touch == isOn
		})
	case keyLDAC:
		return session.applyExclusive(ctx, isOn, itemLDAC, itemTwoDevices)
	default:
		return session.applyExclusive(ctx, isOn, itemTwoDevices, itemLDAC)
	}
}

// applyExclusive sets LDAC or the second device, of which the earbuds allow only one. Like SOUNDPEATS' app, it first
// sends the opposite of the other one.
func (session *capsule) applyExclusive(ctx context.Context, isOn bool, chosen, other byte) error {
	settings := []item{{id: other, value: encodeSwitch(!isOn, 1, 0)}, {id: chosen, value: encodeSwitch(isOn, 1, 0)}}

	// Without LDAC the earbuds do not have to go on to a second device.
	if chosen == itemLDAC && !isOn {
		settings = settings[1:]
	}

	for _, setting := range settings {
		err := session.send(ctx, setting)
		if err != nil {
			return err
		}

		err = session.pause(ctx)
		if err != nil {
			return err
		}
	}

	return errors.Join(session.request(ctx, itemLDAC), session.request(ctx, itemTwoDevices))
}

func (session *capsule) applyGesture(ctx context.Context, value json.RawMessage) error {
	assignment, err := decodeValue[keyAssignment](value)
	if err != nil {
		return err
	}

	gesture, err := choose(capsuleKeys(), assignment.Slot)
	if err != nil {
		return err
	}

	function, err := choose(keyFunctions(), assignment.Function)
	if err != nil {
		return err
	}

	err = session.write(ctx, capsuleGestures, []byte{gesture, function})
	if err != nil {
		return err
	}

	err = session.pause(ctx)
	if err != nil {
		return err
	}

	err = session.take(ctx, capsuleGestures, session.takeGestures)
	if err == nil && session.shared.get().Keys[assignment.Slot] != assignment.Function {
		return fmt.Errorf("%w: the earbuds kept the earlier function", errRefused)
	}

	return err
}

func (session *capsule) applyEqualizer(ctx context.Context, value json.RawMessage) error {
	requested, err := decodeValue[curve](value)
	if err != nil {
		return err
	}

	if session.shared.get().Equalizer == nil {
		return fmt.Errorf("%w: the equalizer of this firmware is not known", errRefused)
	}

	err = capsuleEqualizer().check(requested)
	if err != nil {
		return err
	}

	encoded := encodeCapsuleCurve(requested)

	err = session.write(ctx, capsuleCurve, encoded)
	if err != nil {
		return err
	}

	// SOUNDPEATS' app does not read it back either.
	session.takeCurve(encoded)

	return nil
}

// change sends a setting and waits until the earbuds have it.
func (session *capsule) change(ctx context.Context, setting item, isDone func(current state) bool) error {
	err := session.send(ctx, setting)
	if err != nil {
		return err
	}

	for range capsuleReadTries {
		session.waitTold(ctx)

		if isDone(session.shared.get()) {
			return nil
		}

		err = session.take(ctx, capsuleSettings, session.takeSettings)
		if err != nil {
			return err
		}

		if isDone(session.shared.get()) {
			return nil
		}
	}

	return fmt.Errorf("%w: the earbuds kept the earlier value", errRefused)
}

func (session *capsule) send(ctx context.Context, setting item) error {
	select {
	case <-session.told:
	default:
	}

	return session.write(ctx, capsuleCommand, setting.packet())
}

// request asks for an item that the settings leave out. It comes as an announcement.
func (session *capsule) request(ctx context.Context, id byte) error {
	err := session.send(ctx, item{id: itemRequest, value: []byte{id}})
	if err != nil {
		return err
	}

	session.waitTold(ctx)

	return nil
}

func (session *capsule) waitTold(ctx context.Context) {
	select {
	case <-ctx.Done():
	case <-session.told:
	case <-time.After(capsuleSettle):
	}
}

func (session *capsule) pause(ctx context.Context) error {
	select {
	case <-ctx.Done():
		return ctx.Err() //nolint:wrapcheck // The caller knows why it stopped.
	case <-session.done():
		return errClosed
	case <-time.After(capsuleSettle):
		return nil
	}
}

func (session *capsule) takeBattery(value []byte) {
	levels := map[string]battery{}

	for index, side := range []string{"left", "right", "case"} {
		if index < len(value) {
			setBattery(levels, side, value[index])
		}
	}

	session.shared.update(func(current *state) { current.Battery = levels })
}

func (session *capsule) takeSettings(packet []byte) {
	settings := decodePacket(packet)

	session.shared.update(func(current *state) {
		for _, setting := range settings {
			current.takeCapsuleItem(setting)
		}
	})

	for _, setting := range settings {
		if setting.id == itemNoise || setting.id == itemNoiseSimple {
			session.mutex.Lock()
			session.noiseItem = setting.id
			session.mutex.Unlock()
		}
	}

	select {
	case session.told <- struct{}{}:
	default:
	}
}

func (current *state) takeCapsuleItem(setting item) {
	first := setting.value[0]

	switch setting.id {
	case itemNoiseSimple:
		current.Noise = decodeSimpleNoise(first)
	case itemNoise:
		if decoded := decodeNoise(setting.value); decoded != nil {
			current.Noise = &noise{Mode: decoded.Mode}
		}
	case itemGame:
		current.Game = new(first == capsuleOn)
	case itemTouchOff:
		current.Touch = new(first != capsuleOn)
	case itemLDAC:
		current.LDAC = new(first == 1)
	case itemTwoDevices:
		current.TwoDevices = new(first == 1)
	default:
	}
}

// decodeSimpleNoise reads the noise item of one byte. Other models of the family have several values per mode, and all
// those of transparency start with A.
func decodeSimpleNoise(value byte) *noise {
	const highDigit = 0xF0

	switch {
	case value == capsuleOff:
		return &noise{Mode: modeOff}
	case value&highDigit == simpleTransparency&highDigit:
		return &noise{Mode: modeTransparency}
	default:
		return &noise{Mode: modeANC}
	}
}

func (session *capsule) takeGestures(value []byte) {
	keys := map[string]string{}

	for ; len(value) >= gestureSize; value = value[gestureSize:] {
		slot, isSlot := nameOf(capsuleKeys(), value[0])
		function, isFunction := nameOf(keyFunctions(), value[1])

		if isSlot && isFunction {
			keys[slot] = function
		}
	}

	session.shared.update(func(current *state) { current.Keys = keys })
}

func (session *capsule) takeCurve(value []byte) {
	decoded, _ := decodeCapsuleCurve(value)

	session.shared.update(func(current *state) { current.Equalizer = &decoded })
}
