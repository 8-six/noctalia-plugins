package main

import (
	"fmt"
	"math"
	"slices"
)

const (
	customPreset = "custom"
	sampleRate   = 44100
	hundredths   = 100

	lowestAudible  = 20
	highestAudible = 20000
	audibleStep    = 5
)

// band is a peaking filter, with the gain in dB. Only the QCY H3 Pro has kinds of filters.
type band struct {
	frequency int
	gain      float64
	quality   float64
	kind      byte
}

// curve is what the equalizer is set to: a preset by name, or gains of the user.
type curve struct {
	Preset string    `json:"preset"`
	Gains  []float64 `json:"gains,omitempty"`
}

type preset struct {
	name      string
	index     byte
	gains     []float64
	qualities []float64
}

// equalizerFeatures is what the panel must know to draw an equalizer.
type equalizerFeatures struct {
	Limit       float64  `json:"limit"`
	Frequencies []int    `json:"frequencies"`
	Presets     []string `json:"presets"`
}

func (features equalizerFeatures) check(requested curve) error {
	if requested.Preset != customPreset {
		if !slices.Contains(features.Presets, requested.Preset) {
			return fmt.Errorf("%w: preset %q", errRefused, requested.Preset)
		}

		return nil
	}

	isTooFar := func(gain float64) bool { return math.Abs(gain) > features.Limit }

	if len(requested.Gains) != len(features.Frequencies) || slices.ContainsFunc(requested.Gains, isTooFar) {
		return fmt.Errorf("%w: the equalizer takes a gain up to %g dB for each of its %d bands",
			errRefused, features.Limit, len(features.Frequencies))
	}

	return nil
}

func presetNames(presets []preset) []string {
	names := make([]string, 0, len(presets))

	for _, known := range presets {
		names = append(names, known.name)
	}

	return names
}

func toHundredths(value float64) int16 {
	return int16(math.Round(value * hundredths))
}

// highestGain returns the highest gain of all bands together, and its frequency.
func highestGain(bands []band) (gain float64, frequency int) {
	frequency = lowestAudible

	for candidate := lowestAudible; candidate <= highestAudible; candidate += audibleStep {
		var total float64

		for _, filter := range bands {
			total += filter.gainAt(candidate)
		}

		if total > gain {
			gain, frequency = total, candidate
		}
	}

	return gain, frequency
}

// gainAt returns the response of the filter at a frequency, in dB, from the peaking filter of the RBJ cookbook.
func (filter band) gainAt(frequency int) float64 {
	if filter.gain == 0 {
		return 0
	}

	omega := 2 * math.Pi * float64(filter.frequency) / sampleRate
	alpha := math.Sin(omega) / (2 * filter.quality)
	amplitude := math.Pow(10, filter.gain/40)
	middle := -2 * math.Cos(omega)
	cosine := math.Cos(2 * math.Pi * float64(frequency) / sampleRate)

	above := powerAt(cosine, 1+alpha*amplitude, middle, 1-alpha*amplitude)
	below := powerAt(cosine, 1+alpha/amplitude, middle, 1-alpha/amplitude)

	return 10 * math.Log10(above/below)
}

// powerAt returns the squared size of a quadratic of z, at the angle of a cosine.
func powerAt(cosine, first, middle, last float64) float64 {
	return first*first + middle*middle + last*last +
		2*middle*(first+last)*cosine + 2*first*last*(2*cosine*cosine-1)
}
