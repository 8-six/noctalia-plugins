package main

import (
	"slices"
	"sync"
)

// fakeCapsule answers like a SOUNDPEATS Capsule3 Pro+.
type fakeCapsule struct {
	firmware string

	mutex    sync.Mutex
	notify   func(characteristic uint16, value []byte)
	settings []item
	// hidden are the items that the settings leave out.
	hidden   map[byte]byte
	gestures []byte
	curve    []byte
	battery  []byte
}

func newFakeCapsule() *fakeCapsule {
	return &fakeCapsule{
		firmware: "SPTS04PRO_20240501_V12",
		settings: []item{
			{id: itemNoiseSimple, value: []byte{simpleANC}},
			{id: itemGame, value: []byte{capsuleOff}},
			{id: itemTouchOff, value: []byte{capsuleOff}},
		},
		hidden:   map[byte]byte{itemLDAC: 1, itemTwoDevices: 0},
		gestures: []byte{1, 6, 2, 5, 3, 1, 4, 1, 5, 7, 6, 4, 9, 11, 10, 3},
		curve:    encodeCapsuleCurve(curve{Preset: defaultPreset}),
		battery:  []byte{99, 100, 0},
	}
}

func (*fakeCapsule) advertise() fakeAdvertisement {
	return fakeAdvertisement{
		name:    capsuleName,
		company: capsuleCompany,
		service: capsuleService,
		mtu:     247,
		characteristics: map[uint16][]string{
			capsuleVersion:  {"read"},
			capsuleBattery:  {"read", "notify"},
			capsuleCurve:    {"read", "write-without-response"},
			capsuleGestures: {"read", "write-without-response"},
			capsuleCommand:  {"write-without-response"},
			capsuleSettings: {"read", "notify"},
		},
	}
}

func (fake *fakeCapsule) attach(notify func(characteristic uint16, value []byte), _ func()) {
	fake.notify = notify
}

func (fake *fakeCapsule) read(characteristic uint16) []byte {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	switch characteristic {
	case capsuleVersion:
		return []byte(fake.firmware)
	case capsuleBattery:
		return fake.battery
	case capsuleCurve:
		return fake.curve
	case capsuleGestures:
		return fake.gestures
	default:
		return packetOf(fake.settings...)
	}
}

func packetOf(settings ...item) []byte {
	var content []byte

	for _, setting := range settings {
		content = append(content, setting.encode()...)
	}

	return append([]byte{packetMark, byte(len(content))}, content...)
}

func (fake *fakeCapsule) write(characteristic uint16, data []byte) {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	switch characteristic {
	case capsuleCurve:
		fake.curve = data
	case capsuleGestures:
		for pair := range slices.Chunk(fake.gestures, gestureSize) {
			if pair[0] == data[0] {
				pair[1] = data[1]
			}
		}
	default:
		for _, requested := range decodePacket(data) {
			fake.obey(requested)
		}
	}
}

func (fake *fakeCapsule) obey(requested item) {
	if requested.id == itemRequest {
		if value, isHidden := fake.hidden[requested.value[0]]; isHidden {
			fake.tell(item{id: requested.value[0], value: []byte{value}})
		}

		return
	}

	if _, isHidden := fake.hidden[requested.id]; isHidden {
		fake.hidden[requested.id] = requested.value[0]

		if requested.value[0] == 1 {
			fake.hidden[itemLDAC+itemTwoDevices-requested.id] = 0
		}

		return
	}

	index := slices.IndexFunc(fake.settings, func(known item) bool { return known.id == requested.id })
	if index >= 0 {
		fake.settings[index] = requested
		fake.tell(requested)
	}
}

func (fake *fakeCapsule) tell(setting item) {
	fake.notify(capsuleSettings, packetOf(setting))
}

// touch turns noise cancelling off with a touch, which it announces.
func (fake *fakeCapsule) touch() {
	fake.write(capsuleCommand, item{id: itemNoiseSimple, value: []byte{capsuleOff}}.packet())
}

func (fake *fakeCapsule) drain() {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	fake.battery = []byte{20, chargingFlag | 15, 0}
	fake.notify(capsuleBattery, fake.battery)
}
