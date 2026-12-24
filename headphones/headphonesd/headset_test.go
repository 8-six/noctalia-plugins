package main

import (
	"encoding/json"
	"errors"
	"reflect"
	"testing"
)

func TestBatteryLeavesOutASideThatIsNotThere(t *testing.T) {
	t.Parallel()

	levels := map[string]battery{}
	setBattery(levels, "left", 80)
	setBattery(levels, "right", 0x80|15)
	setBattery(levels, "case", 0)
	setBattery(levels, "main", 0x7F)

	want := map[string]battery{"left": {Level: 80}, "right": {Level: 15, IsCharging: true}}
	if !reflect.DeepEqual(levels, want) {
		t.Errorf("levels = %v, want %v", levels, want)
	}
}

func TestNumberStaysInItsRange(t *testing.T) {
	t.Parallel()

	for encoded, want := range map[string]error{
		"0": nil, "100": nil, "101": errRefused, "-1": errRefused, `"a"`: errRefused,
	} {
		if _, err := decodeNumber(json.RawMessage(encoded), 100); !errors.Is(err, want) {
			t.Errorf("decodeNumber(%s) = %v, want %v", encoded, err, want)
		}
	}
}
