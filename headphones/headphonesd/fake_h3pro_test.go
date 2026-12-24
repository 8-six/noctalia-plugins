package main

import (
	"bytes"
	"encoding/hex"
	"sync"
)

const (
	// What a QCY H3 Pro answered to the first command and to the one that reads the native settings.
	h3ProGreeting = "" +
		"0200200501000000010902aabbccddeeff8e0107040000000900000305053302060a04080100010409000000050a1c524177" +
		"110b30313233343536373839414243444546150c6a6c5f73646b5f61633639375f7075626c697368050d0110021c081100aa" +
		"bbcc11223302120003134200051500000000"
	h3ProNative = "04005d0000" +
		"0b015143592048332050726f020a02020c320205015b02030106030200030300030400030502038106038280038380038480" +
		"03858005010505020005030005040005050305810505828005838005848005858007010107020707037f0704000705000781" +
		"800782800783800784800785800400640000020402070605d61c524177"
)

// fakeH3Pro answers like a QCY H3 Pro.
type fakeH3Pro struct {
	product string

	mutex    sync.Mutex
	decoder  frameDecoder
	notify   func(characteristic uint16, value []byte)
	restart  func()
	native   []byte
	settings map[byte][]byte
	// silences is how many commands it still ignores.
	silences  int
	isGreeted bool
}

func newFakeH3Pro() *fakeH3Pro {
	return &fakeH3Pro{
		product: h3ProProduct,
		native:  unhex(h3ProNative),
		settings: map[byte][]byte{
			itemNoise:         {1, 1, 2},
			itemEqualizer:     encodeH3ProCurve(curve{Preset: "rock"}),
			itemLDAC:          {0},
			itemTwoDevices:    {0},
			itemSpatial:       {0},
			itemPromptVolume:  {5, 8},
			itemIdlePowerOff:  {5, 0},
			itemPowerOffTimer: {0xFF, 0xFF, 0, 0},
			itemLanguage:      []byte("JL00"),
		},
	}
}

func unhex(text string) []byte {
	decoded, err := hex.DecodeString(text)
	if err != nil {
		panic(err)
	}

	return decoded
}

func (fake *fakeH3Pro) advertise() fakeAdvertisement {
	return fakeAdvertisement{
		name:    h3ProName,
		company: h3ProCompany,
		service: h3ProService,
		mtu:     smallestMTU,
		characteristics: map[uint16][]string{
			h3ProWriter:   {"write-without-response"},
			h3ProNotifier: {"notify"},
		},
	}
}

func (fake *fakeH3Pro) attach(notify func(characteristic uint16, value []byte), restart func()) {
	fake.notify = notify
	fake.restart = func() {
		fake.isGreeted = false

		go restart()
	}
}

func (*fakeH3Pro) read(uint16) []byte {
	return nil
}

func (fake *fakeH3Pro) write(_ uint16, data []byte) {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	for _, message := range fake.decoder.feed(data) {
		if message.isCommand() {
			fake.obey(message.opcode, message.payload[0], message.payload[1:])
		}
	}
}

func (fake *fakeH3Pro) send(message frame) {
	fake.notify(h3ProNotifier, message.encode())
}

func (fake *fakeH3Pro) reply(opcode, serial byte, data ...byte) {
	fake.send(frame{opcode: opcode, payload: append([]byte{0, serial}, data...)})
}

func (fake *fakeH3Pro) obey(opcode, serial byte, parameters []byte) {
	if opcode == opcodeTarget {
		fake.isGreeted = true
		fake.reply(opcode, serial, bytes.Replace(unhex(h3ProGreeting), unhex(h3ProProduct), unhex(fake.product), 1)...)

		return
	}

	if !fake.isGreeted {
		return
	}

	if fake.silences > 0 {
		fake.silences--

		return
	}

	switch opcode {
	case opcodeGet:
		fake.reply(opcode, serial, fake.native...)
	case opcodeSet:
		end := len(parameters) - 1
		fake.setNative(parameters[end-2:end], parameters[end])
		fake.reply(opcode, serial, 0)
	case opcodeCustom:
		fake.obeyCustom(serial, decodeItems(parameters)[0])
	default:
	}
}

// setNative changes the byte after a mark: the length and id of a record, or the button and action of a key.
func (fake *fakeH3Pro) setNative(mark []byte, value byte) {
	fake.native[bytes.Index(fake.native, mark)+len(mark)] = value
}

func (fake *fakeH3Pro) obeyCustom(serial byte, requested item) {
	switch requested.id {
	case itemRequest:
		id := requested.value[0]
		fake.reply(opcodeCustom, serial, item{id: id, value: fake.settings[id]}.encode()...)

		return
	case itemLDAC, itemTwoDevices:
		fake.settings[requested.id] = requested.value
		fake.restart()

		return
	case itemPromptVolume:
		requested.value = []byte{requested.value[0], 8}
	case itemPowerOffTimer:
		requested.value = append(requested.value[:2:2], requested.value[:2]...)
	default:
	}

	fake.settings[requested.id] = requested.value
	fake.reply(opcodeCustom, serial)
}

// ignore makes it miss the next commands.
func (fake *fakeH3Pro) ignore(count int) {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	fake.silences = count
}

// pressNoise turns noise cancelling off with a button, which it announces.
func (fake *fakeH3Pro) pressNoise() {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	fake.settings[itemNoise] = []byte{2, 0, 0}
	fake.send(frame{flags: flagCommand, opcode: opcodeCustom, payload: unhex("061703020000")})
}

// pressGame turns the game mode on with a button, after which it asks to be read again.
func (fake *fakeH3Pro) pressGame() {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	fake.setNative([]byte{2, nativeGame}, gameOn)
	fake.send(frame{flags: flagCommand | flagWantsReply, opcode: opcodeReread, payload: []byte{0x0E, 0}})
}
