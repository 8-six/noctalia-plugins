package main

import (
	"encoding/json"
	"reflect"
	"slices"
	"testing"
)

func TestCapsuleSaysWhatItHas(t *testing.T) {
	known := startDaemon(t, newFakeCapsule()).connect()

	want := state{
		Firmware:   "SPTS04PRO_20240501_V12",
		Battery:    map[string]battery{"left": {Level: 99}, "right": {Level: 100}},
		Noise:      &noise{Mode: modeANC},
		Equalizer:  &curve{Preset: "default"},
		Game:       new(false),
		LDAC:       new(true),
		TwoDevices: new(false),
		Touch:      new(true),
		Keys: map[string]string{
			"left_tap": "volume_down", "right_tap": "volume_up", "left_double": "play", "right_double": "play",
			"left_triple": "game", "right_triple": "assistant", "left_hold": "noise", "right_hold": "next",
		},
	}

	if !reflect.DeepEqual(known.State, want) {
		got, _ := json.Marshal(known.State) //nolint:errchkjson // It came from JSON.
		t.Errorf("state = %s", got)
	}
}

func TestCapsuleTakesEverySetting(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())
	daemon.connect()

	tests := []struct {
		key   string
		value string
		isSet func(current state) bool
	}{
		{keyNoise, `{"mode":"transparency"}`, func(current state) bool { return current.Noise.Mode == modeTransparency }},
		{keyNoise, `{"mode":"off"}`, func(current state) bool { return current.Noise.Mode == modeOff }},
		{keyNoise, `{"mode":"anc"}`, func(current state) bool { return current.Noise.Mode == modeANC }},
		{keyGame, "true", func(current state) bool { return *current.Game }},
		{"touch", "false", func(current state) bool { return !*current.Touch }},
		{"touch", "true", func(current state) bool { return *current.Touch }},
		{keyEqualizer, `{"preset":"rock"}`, func(current state) bool { return current.Equalizer.Preset == "rock" }},
		{keyEqualizer, `{"preset":"custom","gains":[1,0,0,0,0,0,0,0,0,-6]}`, func(current state) bool {
			return reflect.DeepEqual(current.Equalizer.Gains, []float64{1, 0, 0, 0, 0, 0, 0, 0, 0, -6})
		}},
		{"key", `{"slot":"left_triple","function":"none"}`, func(current state) bool {
			return current.Keys["left_triple"] == "none"
		}},
		// The earbuds have one or the other.
		{keyTwoDevices, "true", func(current state) bool { return *current.TwoDevices && !*current.LDAC }},
		{keyLDAC, "true", func(current state) bool { return *current.LDAC && !*current.TwoDevices }},
	}

	for _, test := range tests {
		daemon.mustSet(test.key, test.value)
		daemon.await(func(known description) bool { return test.isSet(known.State) })
	}

	if daemon.set("balance", "50") == nil {
		t.Error("it took a setting that it does not have")
	}
}

func TestCapsuleSpeaksTheOtherNoiseFormat(t *testing.T) {
	headphones := newFakeCapsule()
	headphones.settings[0] = item{id: itemNoise, value: []byte{1, 5, 0}}

	daemon := startDaemon(t, headphones)

	if known := daemon.connect(); *known.State.Noise != (noise{Mode: modeANC}) {
		t.Errorf("noise = %+v", known.State.Noise)
	}

	daemon.mustSet(keyNoise, `{"mode":"transparency"}`)
	daemon.await(func(known description) bool { return known.State.Noise.Mode == modeTransparency })

	want := item{id: itemNoise, value: []byte{3, 1, 4}}
	if got := decodePacket(headphones.read(capsuleSettings)); !slices.ContainsFunc(got, func(setting item) bool {
		return reflect.DeepEqual(setting, want)
	}) {
		t.Errorf("the earbuds have %v, want %v", got, want)
	}
}

func TestCapsuleFollowsTheEarbuds(t *testing.T) {
	headphones := newFakeCapsule()
	daemon := startDaemon(t, headphones)
	daemon.connect()

	headphones.touch()
	daemon.await(func(known description) bool { return known.State.Noise.Mode == modeOff })

	headphones.drain()
	daemon.await(func(known description) bool {
		return known.State.Battery["right"] == battery{Level: 15, IsCharging: true}
	})
}

func TestEqualizerOfTheCapsule3ProIsNotOffered(t *testing.T) {
	headphones := newFakeCapsule()
	headphones.firmware = "SPTS04_20240101_V10"

	daemon := startDaemon(t, headphones)

	if known := daemon.connect(); known.State.Equalizer != nil {
		t.Errorf("equalizer = %+v, want none", known.State.Equalizer)
	}

	if daemon.set(keyEqualizer, `{"preset":"rock"}`) == nil {
		t.Error("it wrote an equalizer that may be tuned for another model")
	}
}

func TestAnotherFirmwareIsUnsupported(t *testing.T) {
	headphones := newFakeCapsule()
	headphones.firmware = "OTHER_1"

	daemon := startDaemon(t, headphones)
	daemon.bluez.call()
	daemon.awaitStatus(statusUnsupported)
}
