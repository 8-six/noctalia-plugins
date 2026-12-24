package main

import (
	"encoding/hex"
	"reflect"
	"strings"
	"testing"
)

// capsuleTuningBytes are the header and the six bands that SOUNDPEATS puts before the ones of the user.
const capsuleTuningBytes = "000000" +
	"1400a8fd6e00" + "32009cff3200" + "dc00b4fb3c00" + "840364006400" + "f00af4015000" + "401fa8fdb400"

func TestCapsuleCurveHasTheTuningAndTheGains(t *testing.T) {
	t.Parallel()

	encoded := encodeCapsuleCurve(curve{Preset: customPreset, Gains: []float64{1, 0, 0, 0, 0, 0, 0, 0, 0, -6}})
	got := hex.EncodeToString(encoded)

	// 31 Hz at +1 dB and 16 kHz at -6 dB, both with a quality of 1.8.
	if !strings.HasPrefix(got, capsuleTuningBytes+"1f006400b400") || !strings.HasSuffix(got, "803ea8fdb400") {
		t.Errorf("encodeCapsuleCurve() = %s", got)
	}

	if len(encoded) != 99 {
		t.Errorf("it has %d bytes, want 99", len(encoded))
	}
}

func TestCapsuleCurvesAreReadBack(t *testing.T) {
	t.Parallel()

	for _, name := range append([]string{customPreset}, capsuleEqualizer().Presets...) {
		want := curve{Preset: name}
		if name == customPreset {
			want.Gains = []float64{1, -2.5, 0, 0, 0, 0, 0, 0, 3, -6}
		}

		if got, isKnown := decodeCapsuleCurve(encodeCapsuleCurve(want)); !isKnown || !reflect.DeepEqual(got, want) {
			t.Errorf("decodeCapsuleCurve() = %v, %t, want %v", got, isKnown, want)
		}
	}
}

func TestCapsuleCurveOfAnotherAppIsUnknown(t *testing.T) {
	t.Parallel()

	another := encodeCapsuleCurve(curve{Preset: defaultPreset})
	another[capsuleHeaderSize]++

	for name, value := range map[string][]byte{"another tuning": another, "zeros": make([]byte, 99), "nothing": nil} {
		if got, isKnown := decodeCapsuleCurve(value); isKnown {
			t.Errorf("%s: decodeCapsuleCurve() = %v, want none", name, got)
		}
	}
}
