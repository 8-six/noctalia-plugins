package main

import (
	"errors"
	"math"
	"testing"
)

func TestEqualizerRefusesWhatTheHeadphonesCannotDo(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name      string
		requested curve
		want      error
	}{
		{"a preset", curve{Preset: "rock"}, nil},
		{"the limit", curve{Preset: customPreset, Gains: []float64{8, -8, 0, 0, 0, 0, 0, 0, 0, 0}}, nil},
		{"over the limit", curve{Preset: customPreset, Gains: []float64{8.1, 0, 0, 0, 0, 0, 0, 0, 0, 0}}, errRefused},
		{"few bands", curve{Preset: customPreset, Gains: []float64{1}}, errRefused},
		{"an unknown preset", curve{Preset: "jazz"}, errRefused},
		{"the preset of another setting", curve{Preset: spatialPreset}, errRefused},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()

			if err := h3ProEqualizer().check(test.requested); !errors.Is(err, test.want) {
				t.Errorf("check() = %v, want %v", err, test.want)
			}
		})
	}
}

func TestFilterPeaksAtItsFrequency(t *testing.T) {
	t.Parallel()

	filter := band{frequency: 1000, gain: 6, quality: 1}

	if got := filter.gainAt(1000); math.Abs(got-6) > 0.001 {
		t.Errorf("gainAt(1000) = %g, want 6", got)
	}

	if got := filter.gainAt(20); math.Abs(got) > 0.05 {
		t.Errorf("gainAt(20) = %g, want about 0", got)
	}

	gain, frequency := highestGain([]band{filter, {frequency: 100, gain: -6, quality: 1}})
	if frequency < 990 || frequency > 1020 || math.Abs(gain-6) > 0.1 {
		t.Errorf("highestGain() = %g at %d Hz, want about 6 at 1000 Hz", gain, frequency)
	}
}
