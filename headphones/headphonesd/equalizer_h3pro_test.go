package main

import (
	"encoding/hex"
	"slices"
	"testing"
)

// The bytes are those that a QCY H3 Pro took from QCY's app, as recorded by github.com/jvdutrag/h3p.
func TestH3ProCurvesMatchTheOnesOfTheApp(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name      string
		requested curve
		want      string
	}{
		{"spatial", curve{Preset: "spatial"}, "0a70fe1e0000004600002d00d4fe460002780044fd640002dc000afb4600028403c80096000214050cfec80002f00a2c01b400027017c800c800024c1d0afb2c0102f82a70fefa0002"},
		{"default", curve{Preset: "default"}, "0170fe1e0000004600002d00d4fe460002780044fd640002dc000afb4600028403c80096000214050cfec80002f00a2c01b400027017c800c800024c1d0afb2c0102f82a70fefa0002"},
		{"pop", curve{Preset: "pop"}, "0270fe1e0000003200002d00e0fc32000278007cfc640002dc000afb4600028403c80096000214050cfec80002f00a2c01b400027017c8006400024c1d50fb2c0102f82a38fffa0002"},
		{"bass", curve{Preset: "bass"}, "0370fe1e0000005000002d002c0146000278000cfe640002dc0018fc4600028403c800960002140544fd960002f00a0000b40002701738ff4600024c1d0afb2c0102f82aa8fd960002"},
		{"rock", curve{Preset: "rock"}, "0470fe1e0000004600002d00c80046000278000cfe640002dc0050fb4600028403d4fe320002140544fdb40002f00af4016400027017c8006400024c1d18fc2c0102f82a38fffa0002"},
		{"soft", curve{Preset: "soft"}, "0570fe1e0000004600002d000cfe320002780044fd640002dc000afb3200028403c80096000214050cfec80002f00a2c01b4000270176400c800024c1d0afbc80002f82a70fec80002"},
		{"classical", curve{Preset: "classical"}, "0670fe1e0000004600002d0064004600027800d4fe640002dc00e0fc4600028403c80064000214050cfec80002f00a2c01b400027017c800c800024c1d0afb2c0102f82a70fefa0002"},
		{
			"master -2.38",
			curve{Preset: customPreset, Gains: []float64{5, 2, 0, 0, 0, 0, 0, 1, 2, 3}},
			"ff12ff2000f4012800ff4000c8007800ff7d0000009600fffa0000009600fff40100007800ffe80300005000ffd00700007800ffa00f64007800ff401fc8007800ff803e2c017800ff",
		},
		{
			"master -5.16",
			curve{Preset: customPreset, Gains: []float64{6, 4, 1, 0, 0, 0, 0, 0, 0, 0}},
			"fffcfd200058022800ff400090017800ff7d0064009600fffa0000009600fff40100007800ffe80300005000ffd00700007800ffa00f00007800ff401f00007800ff803e00007800ff",
		},
		{
			"master 0",
			curve{Preset: customPreset, Gains: []float64{0, 0, 0, 0, 0, 0, 0, 0, 0, 0}},
			"ff0000200000002800ff400000007800ff7d0000009600fffa0000009600fff40100007800ffe80300005000ffd00700007800ffa00f00007800ff401f00007800ff803e00007800ff",
		},
		{
			"master -1.11",
			curve{Preset: customPreset, Gains: []float64{0, 0, 0, 0, 0, 0, 0, 0, 8, 8}},
			"ff91ff200000002800ff400000007800ff7d0000009600fffa0000009600fff40100007800ffe80300005000ffd00700007800ffa00f00007800ff401f20037800ff803e20037800ff",
		},
		{
			"master 0",
			curve{Preset: customPreset, Gains: []float64{-8, -8, -8, -8, -8, -8, -8, -8, -8, -8}},
			"ff00002000e0fc2800ff4000e0fc7800ff7d00e0fc9600fffa00e0fc9600fff401e0fc7800ffe803e0fc5000ffd007e0fc7800ffa00fe0fc7800ff401fe0fc7800ff803ee0fc7800ff",
		},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()

			encoded := encodeH3ProCurve(test.requested)
			if got := hex.EncodeToString(encoded); got != test.want {
				t.Fatalf("encodeH3ProCurve() = %s, want %s", got, test.want)
			}

			decoded, isKnown := decodeH3ProCurve(encoded)
			if !isKnown || decoded.Preset != test.requested.Preset || !slices.Equal(decoded.Gains, test.requested.Gains) {
				t.Errorf("decodeH3ProCurve() = %v, %t, want %v", decoded, isKnown, test.requested)
			}
		})
	}
}
