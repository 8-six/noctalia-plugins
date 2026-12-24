package main

import (
	"reflect"
	"testing"
)

func TestAdvertisementNamesTheAudioSides(t *testing.T) {
	t.Parallel()

	// What a QCY H3 Pro and a pair of earbuds put after the company, with made-up addresses.
	tests := []struct {
		name string
		data string
		want []string
	}{
		{"headphones", "4177000000500000000000" + "f1f0f2010000", []string{"F0:F1:F2:00:00:01"}},
		{
			"earbuds",
			"4177000000500000000000" + "f1f0f2010000" + "00" + "a2a1a3b6b5b4",
			[]string{"F0:F1:F2:00:00:01", "A1:A2:A3:B4:B5:B6"},
		},
		{"too short", "4177", nil},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()

			if got := advertisedAddresses(unhex(test.data)); !reflect.DeepEqual(got, test.want) {
				t.Errorf("advertisedAddresses() = %v, want %v", got, test.want)
			}
		})
	}
}

func TestScanEndsWhenTheHeadphonesAreFound(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())
	daemon.connect()

	for _, call := range []string{"StartDiscovery", "StopDiscovery"} {
		if count := daemon.bluez.callCount(call); count != 1 {
			t.Errorf("%d calls of %s, want 1", count, call)
		}
	}
}

func TestTheOnlyPairNearbyIsOursWithoutAnAddress(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())
	daemon.bluez.advertised = make([]byte, 24)

	daemon.connect()
}
