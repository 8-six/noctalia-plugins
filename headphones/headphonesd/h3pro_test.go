package main

import (
	"encoding/json"
	"reflect"
	"testing"
	"time"
)

func TestH3ProSaysWhatItHas(t *testing.T) {
	known := startDaemon(t, newFakeH3Pro()).connect()

	want := state{
		Firmware:     "0.5.3.3",
		Battery:      map[string]battery{"main": {Level: 100}},
		Noise:        &noise{Mode: modeANC, Scene: "noise", Level: 2},
		Equalizer:    &curve{Preset: "rock"},
		Game:         new(false),
		LDAC:         new(false),
		TwoDevices:   new(false),
		Spatial:      new(false),
		Balance:      new(50),
		PromptVolume: new(5),
		IdlePowerOff: new(5),
		Timer:        &timer{},
		Language:     "en",
		Keys: map[string]string{
			"minus_tap": "volume_down", "plus_tap": "volume_up", "minus_hold": "previous", "plus_hold": "next",
			"multi_tap": "play", "multi_double": "game", "multi_triple": "none", "multi_quadruple": "none",
			"multi_hold": "none",
		},
	}

	if !reflect.DeepEqual(known.State, want) {
		got, _ := json.Marshal(known.State) //nolint:errchkjson // It came from JSON.
		t.Errorf("state = %s", got)
	}

	if want := []string{"ldac", "two_devices", "spatial"}; !reflect.DeepEqual(known.Restarting, want) {
		t.Errorf("restarts = %v, want %v", known.Restarting, want)
	}
}

func TestH3ProTakesEverySetting(t *testing.T) {
	daemon := startDaemon(t, newFakeH3Pro())
	daemon.connect()

	tests := []struct {
		key   string
		value string
		isSet func(current state) bool
	}{
		{keyNoise, `{"mode":"transparency"}`, func(current state) bool { return current.Noise.Mode == modeTransparency }},
		{keyNoise, `{"mode":"off"}`, func(current state) bool { return current.Noise.Mode == modeOff }},
		{keyNoise, `{"mode":"anc"}`, func(current state) bool {
			return *current.Noise == noise{Mode: modeANC, Scene: "adaptive"}
		}},
		{keyNoise, `{"mode":"anc","scene":"indoor","level":2}`, func(current state) bool {
			return *current.Noise == noise{Mode: modeANC, Scene: "indoor", Level: 2}
		}},
		{keyEqualizer, `{"preset":"bass"}`, func(current state) bool { return current.Equalizer.Preset == "bass" }},
		{keyEqualizer, `{"preset":"custom","gains":[5,2,0,0,0,0,0,1,2,3]}`, func(current state) bool {
			return reflect.DeepEqual(current.Equalizer.Gains, []float64{5, 2, 0, 0, 0, 0, 0, 1, 2, 3})
		}},
		{keyGame, "true", func(current state) bool { return *current.Game }},
		{"balance", "40", func(current state) bool { return *current.Balance == 40 }},
		{"prompt_volume", "8", func(current state) bool { return *current.PromptVolume == 8 }},
		{"idle_power_off", "0", func(current state) bool { return *current.IdlePowerOff == 0 }},
		{"timer", "30", func(current state) bool { return *current.Timer == timer{Minutes: 30, Left: 30} }},
		{"language", `"zh"`, func(current state) bool { return current.Language == "zh" }},
		{"key", `{"slot":"multi_triple","function":"noise"}`, func(current state) bool {
			return current.Keys["multi_triple"] == keyNoise
		}},
	}

	for _, test := range tests {
		daemon.mustSet(test.key, test.value)
		daemon.await(func(known description) bool { return test.isSet(known.State) })
	}
}

func TestH3ProRefusesWhatItCannotDo(t *testing.T) {
	daemon := startDaemon(t, newFakeH3Pro())
	before := daemon.connect().State

	for _, refused := range [][2]string{
		{"balance", "101"},
		{"timer", "721"},
		{"idle_power_off", "7"},
		{"language", `"fr"`},
		{keyNoise, `{"mode":"loud"}`},
		{keyNoise, `{"mode":"anc","scene":"wind","level":1}`},
		{keyEqualizer, `{"preset":"custom","gains":[99,0,0,0,0,0,0,0,0,0]}`},
		{"key", `{"slot":"left_tap","function":"play"}`},
		{"touch", "true"},
	} {
		if daemon.set(refused[0], refused[1]) == nil {
			t.Errorf("it took %s = %s", refused[0], refused[1])
		}
	}

	if after := daemon.last[0].State; !reflect.DeepEqual(after, before) {
		t.Errorf("the state changed to %+v", after)
	}
}

func TestH3ProFollowsItsButtons(t *testing.T) {
	headphones := newFakeH3Pro()
	daemon := startDaemon(t, headphones)
	daemon.connect()

	headphones.pressNoise()
	daemon.await(func(known description) bool { return known.State.Noise.Mode == modeOff })

	headphones.pressGame()
	daemon.await(func(known description) bool { return *known.State.Game })
}

func TestH3ProIsAskedAgainWhenItIsSilent(t *testing.T) {
	headphones := newFakeH3Pro()
	daemon := startDaemon(t, headphones)
	daemon.connect()

	headphones.ignore(1)
	daemon.mustSet("balance", "50")

	headphones.ignore(h3ProTries)

	start := time.Now()
	if daemon.set("balance", "20") == nil || time.Since(start) < h3ProTries*h3ProReplyTimeout {
		t.Errorf("it gave up after %s", time.Since(start))
	}
}

func TestH3ProRestartsForLDAC(t *testing.T) {
	daemon := startDaemon(t, newFakeH3Pro())
	daemon.connect()

	daemon.mustSet(keyLDAC, "true")
	daemon.awaitStatus(statusRestarting)

	if known := daemon.connect(); !*known.State.LDAC {
		t.Error("LDAC is off after the restart")
	}
}

func TestAnotherProductIsUnsupported(t *testing.T) {
	headphones := newFakeH3Pro()
	headphones.product = "1c529999"

	daemon := startDaemon(t, headphones)
	daemon.bluez.call()

	if known := daemon.awaitStatus(statusUnsupported); known.Problem == "" {
		t.Error("it does not say why")
	}
}
