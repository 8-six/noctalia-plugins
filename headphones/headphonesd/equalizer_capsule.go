package main

import (
	"bytes"
	"encoding/binary"
	"slices"
)

const (
	capsuleHeaderSize    = 3
	capsuleBandSize      = 6
	capsuleCustomQuality = 1.8
	capsulePresetQuality = 0.8

	defaultPreset = "default"
)

func capsuleEqualizer() equalizerFeatures {
	return equalizerFeatures{
		Limit:       6,
		Frequencies: []int{31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000},
		Presets:     presetNames(capsulePresets()),
	}
}

func capsulePresets() []preset {
	return []preset{
		{name: defaultPreset, gains: []float64{0, 0, 0, 0, 0, 0, 0, 0, 0, 0}},
		{name: "bass", gains: []float64{2, 2, 2, 2, 1, 0, 0, 0, 0, 0}},
		{name: "less_bass", gains: []float64{-3, -2, -2, -2, -1, 0, 0, 0, 0, 0}},
		{name: "treble", gains: []float64{0, 0, 0, 0, 0, 0, 1, 3, 2, 0}},
		{name: "electronic", gains: []float64{1, 2, 3, 2, 0, -1, 0, 2, 2, 0}},
		{name: "pop", gains: []float64{-4, -1, 1, 2, 1, 0, -2, -1, -2, 0}},
		{name: "classical", gains: []float64{1, 2, 2, 2, 1, -1, -1, -2, -3, 0}},
		{name: "rock", gains: []float64{-2, 2, 2, 3, 2, -3, 1, 3, 2, 0}},
		{name: "folk", gains: []float64{-1, -3, -1, -1, 0, 1, 1, -2, -3, 0}},
		{name: "acg", gains: []float64{1, 2, 2, 2, 1, 1, 3, -1, -2, 3}},
		{name: "hifi", gains: []float64{1, 2, 3, -5, 2, 1, 2, -1, 1, 3}},
		{name: "voice", gains: []float64{-12, -12, 1, 2, 1, 1, 2, 4, -12, -12}},
	}
}

// capsuleTuning returns the bands that SOUNDPEATS writes before the ones of the user.
func capsuleTuning() []band {
	return []band{
		{frequency: 20, gain: -6, quality: 1.1},
		{frequency: 50, gain: -1, quality: .5},
		{frequency: 220, gain: -11, quality: .6},
		{frequency: 900, gain: 1, quality: 1},
		{frequency: 2800, gain: 5, quality: .8},
		{frequency: 8000, gain: -6, quality: 1.8},
	}
}

func encodeCapsuleCurve(requested curve) []byte {
	gains := requested.Gains
	quality := capsuleCustomQuality

	for _, known := range capsulePresets() {
		if known.name == requested.Preset {
			gains = known.gains

			if known.name != defaultPreset {
				quality = capsulePresetQuality
			}
		}
	}

	bands := capsuleTuning()

	for index, frequency := range capsuleEqualizer().Frequencies {
		bands = append(bands, band{frequency: frequency, gain: gains[index], quality: quality})
	}

	// An index and a master gain, both 0 in SOUNDPEATS' app.
	encoded := make([]byte, capsuleHeaderSize, capsuleHeaderSize+len(bands)*capsuleBandSize)

	for _, filter := range bands {
		encoded = binary.LittleEndian.AppendUint16(encoded, uint16(filter.frequency))
		encoded = binary.LittleEndian.AppendUint16(encoded, uint16(toHundredths(filter.gain)))
		encoded = binary.LittleEndian.AppendUint16(encoded, uint16(toHundredths(filter.quality)))
	}

	return encoded
}

// decodeCapsuleCurve reads the equalizer. It refuses a curve that is not one of these.
func decodeCapsuleCurve(value []byte) (curve, bool) {
	for _, known := range capsulePresets() {
		if bytes.Equal(value, encodeCapsuleCurve(curve{Preset: known.name})) {
			return curve{Preset: known.name}, true
		}
	}

	flat := encodeCapsuleCurve(curve{Preset: defaultPreset})
	own := capsuleHeaderSize + len(capsuleTuning())*capsuleBandSize

	if len(value) != len(flat) || !bytes.Equal(value[:own], flat[:own]) {
		return curve{}, false
	}

	var gains []float64

	for encoded := range slices.Chunk(value[own:], capsuleBandSize) {
		gains = append(gains, decodeGain(encoded))
	}

	return curve{Preset: customPreset, Gains: gains}, true
}
