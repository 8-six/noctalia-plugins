package main

import (
	"context"
	"encoding/json"
	"fmt"
	"maps"
	"slices"
	"sync"
)

const (
	modeANC          = "anc"
	modeTransparency = "transparency"
	modeOff          = "off"

	keyNoise      = "noise"
	keyEqualizer  = "equalizer"
	keyLDAC       = "ldac"
	keyTwoDevices = "two_devices"
	keySpatial    = "spatial"
	keyGame       = "game"

	chargingFlag = 0x80
	fullBattery  = 100
)

// headset is an open session with the controls of one pair of headphones.
type headset interface {
	// describe returns what the headphones said, and the settings that now make them restart when changed.
	describe() (state, []string)
	// load reads everything.
	load(ctx context.Context) error
	// refresh reads what changes without an announcement, such as the battery.
	refresh(ctx context.Context) error
	// apply changes a setting, and reads back what the headphones took.
	apply(ctx context.Context, key string, value json.RawMessage) error
	done() <-chan struct{}
	close()
}

// features is what the panel must know to offer the settings of a model.
type features struct {
	// Scenes has the number of levels of each kind of noise cancelling.
	Scenes        map[string]int    `json:"scenes"`
	Equalizer     equalizerFeatures `json:"equalizer"`
	Keys          []string          `json:"keys"`
	Functions     []string          `json:"functions"`
	Languages     []string          `json:"languages,omitempty"`
	PromptVolumes []int             `json:"prompt_volumes,omitempty"`
	IdlePowerOff  []int             `json:"idle_power_off,omitempty"`
	TimerLimit    int               `json:"timer_limit,omitempty"`
}

// state is what the headphones said. A setting that is missing is one that they do not have.
type state struct {
	Firmware     string             `json:"firmware,omitempty"`
	Battery      map[string]battery `json:"battery,omitempty"`
	Noise        *noise             `json:"noise,omitempty"`
	Equalizer    *curve             `json:"equalizer,omitempty"`
	Keys         map[string]string  `json:"keys,omitempty"`
	Game         *bool              `json:"game,omitempty"`
	LDAC         *bool              `json:"ldac,omitempty"`
	TwoDevices   *bool              `json:"two_devices,omitempty"`
	Spatial      *bool              `json:"spatial,omitempty"`
	Touch        *bool              `json:"touch,omitempty"`
	Balance      *int               `json:"balance,omitempty"`
	PromptVolume *int               `json:"prompt_volume,omitempty"`
	IdlePowerOff *int               `json:"idle_power_off,omitempty"`
	Timer        *timer             `json:"timer,omitempty"`
	Language     string             `json:"language,omitempty"`
}

type battery struct {
	Level      int  `json:"level"`
	IsCharging bool `json:"charging"`
}

type noise struct {
	Mode  string `json:"mode"`
	Scene string `json:"scene,omitempty"`
	Level int    `json:"level"`
}

type timer struct {
	Minutes int `json:"minutes"`
	Left    int `json:"left"`
}

type keyAssignment struct {
	Slot     string `json:"slot"`
	Function string `json:"function"`
}

// sharedState is a state that one goroutine writes while others read copies. What it points to never changes.
type sharedState struct {
	mutex    sync.Mutex
	current  state
	onChange func()
}

func (shared *sharedState) get() state {
	shared.mutex.Lock()
	defer shared.mutex.Unlock()

	return shared.current
}

func (shared *sharedState) update(change func(current *state)) {
	shared.mutex.Lock()
	change(&shared.current)
	shared.mutex.Unlock()

	shared.onChange()
}

// setBattery adds a level, whose top bit says it is charging. A side that is not there says 0, or more than 100.
func setBattery(levels map[string]battery, side string, encoded byte) {
	level := int(encoded &^ chargingFlag)

	if level > 0 && level <= fullBattery {
		levels[side] = battery{Level: level, IsCharging: encoded&chargingFlag != 0}
	}
}

func decodeValue[T any](encoded json.RawMessage) (T, error) {
	var value T

	err := json.Unmarshal(encoded, &value)
	if err != nil {
		return value, fmt.Errorf("%w: %s", errRefused, encoded)
	}

	return value, nil
}

// choose returns what a name stands for.
func choose[K comparable, V any](choices map[K]V, name K) (V, error) {
	value, isKnown := choices[name]
	if !isKnown {
		return value, fmt.Errorf("%w: %v", errRefused, name)
	}

	return value, nil
}

func decodeChoice[K comparable, V any](choices map[K]V, encoded json.RawMessage) (V, error) {
	name, err := decodeValue[K](encoded)
	if err != nil {
		var none V

		return none, err
	}

	return choose(choices, name)
}

func decodeNumber(encoded json.RawMessage, highest int) (int, error) {
	number, err := decodeValue[int](encoded)
	if err != nil {
		return 0, err
	}

	if number < 0 || number > highest {
		return 0, fmt.Errorf("%w: %d is not between 0 and %d", errRefused, number, highest)
	}

	return number, nil
}

func nameOf[K, V comparable](choices map[K]V, value V) (K, bool) {
	for name, candidate := range choices {
		if candidate == value {
			return name, true
		}
	}

	var none K

	return none, false
}

func keyFunctions() map[string]byte {
	return map[string]byte{
		"none": 0, "play": 1, "previous": 2, "next": 3, "assistant": 4,
		"volume_up": 5, "volume_down": 6, keyGame: 7, keyNoise: 11,
	}
}

func functionNames() []string {
	return slices.Sorted(maps.Keys(keyFunctions()))
}

func encodeSwitch(isOn bool, onValue, offValue byte) []byte {
	if isOn {
		return []byte{onValue}
	}

	return []byte{offValue}
}
