package main

import (
	"encoding/binary"
	"slices"
)

const (
	h3ProHeaderSize  = 3
	h3ProBandSize    = 7
	h3ProCustomIndex = 0xFF
	h3ProCustomKind  = 0xFF
	h3ProPeakKind    = 2

	spatialPreset = "spatial"

	h3ProPresetMaster = -4
	// The presets ask for more, and QCY's app cuts them here.
	h3ProMostGain = 12.7
	// QCY's app turns a curve down when it goes over this many dB, or over twice as many above the frequency.
	h3ProLoudest        = 4
	h3ProLowestTreble   = 1500
	h3ProMasterHeadroom = 0.5
)

func h3ProEqualizer() equalizerFeatures {
	names := presetNames(h3ProPresets())

	return equalizerFeatures{
		Limit:       8,
		Frequencies: []int{32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000},
		Presets:     slices.DeleteFunc(names, func(name string) bool { return name == spatialPreset }),
	}
}

func h3ProPresets() []preset {
	return []preset{
		{"default", 1, []float64{0, -3, -7, -13, 2, -5, 3, 2, -15, -4}, []float64{.7, .7, 1, .7, 1.5, 2, 1.8, 2, 3, 2.5}},
		{"pop", 2, []float64{0, -8, -9, -15, 2, -5, 3, 2, -12, -2}, []float64{.5, .5, 1, .7, 1.5, 2, 1.8, 1, 3, 2.5}},
		{"bass", 3, []float64{0, 3, -5, -10, 2, -7, 0, -2, -15, -6}, []float64{.8, .7, 1, .7, 1.5, 1.5, 1.8, .7, 3, 1.5}},
		{"rock", 4, []float64{0, 2, -5, -12, -3, -7, 5, 2, -10, -2}, []float64{.7, .7, 1, .7, .5, 1.8, 1, 1, 3, 2.5}},
		{"soft", 5, []float64{0, -5, -7, -15, 2, -5, 3, 1, -15, -4}, []float64{.7, .5, 1, .5, 1.5, 2, 1.8, 2, 2, 2}},
		{"classical", 6, []float64{0, 1, -3, -8, 2, -5, 3, 2, -15, -4}, []float64{.7, .7, 1, .7, 1, 2, 1.8, 2, 3, 2.5}},
		// This one also turns the spatial sound on.
		{
			spatialPreset, 10,
			[]float64{0, -3, -7, -13, 2, -5, 3, 2, -15, -4},
			[]float64{.7, .7, 1, .7, 1.5, 2, 1.8, 2, 3, 2.5},
		},
	}
}

func encodeH3ProCurve(requested curve) []byte {
	for _, known := range h3ProPresets() {
		if known.name != requested.Preset {
			continue
		}

		frequencies := []int{30, 45, 120, 220, 900, 1300, 2800, 6000, 7500, 11000}
		bands := joinBands(frequencies, known.gains, known.qualities, h3ProPeakKind)
		bands[0].kind = 0

		return encodeH3ProBands(known.index, h3ProPresetMaster, bands)
	}

	qualities := []float64{.4, 1.2, 1.5, 1.5, 1.2, .8, 1.2, 1.2, 1.2, 1.2}
	bands := joinBands(h3ProEqualizer().Frequencies, requested.Gains, qualities, h3ProCustomKind)

	return encodeH3ProBands(h3ProCustomIndex, h3ProMasterGain(bands), bands)
}

func joinBands(frequencies []int, gains, qualities []float64, kind byte) []band {
	bands := make([]band, 0, len(frequencies))

	for index, frequency := range frequencies {
		bands = append(bands, band{frequency: frequency, gain: gains[index], quality: qualities[index], kind: kind})
	}

	return bands
}

// h3ProMasterGain returns how much to turn a curve down so it does not distort, with the sums of QCY's app.
func h3ProMasterGain(bands []band) float64 {
	highest, frequency := highestGain(bands)

	limit := float64(h3ProLoudest)
	if frequency >= h3ProLowestTreble {
		limit *= 2
	}

	return min(0, limit-highest-h3ProMasterHeadroom)
}

func encodeH3ProBands(index byte, master float64, bands []band) []byte {
	encoded := binary.LittleEndian.AppendUint16([]byte{index}, uint16(toHundredths(master)))

	for _, filter := range bands {
		gain := max(-h3ProMostGain, min(h3ProMostGain, filter.gain))

		encoded = binary.LittleEndian.AppendUint16(encoded, uint16(filter.frequency))
		encoded = binary.LittleEndian.AppendUint16(encoded, uint16(toHundredths(gain)))
		encoded = binary.LittleEndian.AppendUint16(encoded, uint16(toHundredths(filter.quality)))
		encoded = append(encoded, filter.kind)
	}

	return encoded
}

func decodeH3ProCurve(value []byte) (curve, bool) {
	if len(value) < h3ProHeaderSize || (len(value)-h3ProHeaderSize)%h3ProBandSize != 0 {
		return curve{}, false
	}

	for _, known := range h3ProPresets() {
		if known.index == value[0] {
			return curve{Preset: known.name}, true
		}
	}

	frequencies := h3ProEqualizer().Frequencies
	gains := make([]float64, len(frequencies))

	for encoded := range slices.Chunk(value[h3ProHeaderSize:], h3ProBandSize) {
		index := slices.Index(frequencies, int(binary.LittleEndian.Uint16(encoded)))
		if index >= 0 {
			gains[index] = decodeGain(encoded)
		}
	}

	return curve{Preset: customPreset, Gains: gains}, true
}

// decodeGain reads the gain of an encoded band, which follows the frequency.
func decodeGain(encoded []byte) float64 {
	return float64(int16(binary.LittleEndian.Uint16(encoded[2:]))) / hundredths
}
