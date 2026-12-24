package main

import (
	"encoding/hex"
	"reflect"
	"testing"
)

func TestItemsStopAtTheFirstBadOne(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name string
		data string
		want []item
	}{
		{"two", "17030105000901" + "02", []item{{0x17, []byte{1, 5, 0}}, {0x09, []byte{2}}}},
		{"empty one", "0901020c000901" + "01", []item{{0x09, []byte{2}}}},
		{"cut", "090102170301", []item{{0x09, []byte{2}}}},
		{"nothing", "", nil},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()

			if got := decodeItems(unhex(test.data)); !reflect.DeepEqual(got, test.want) {
				t.Errorf("decodeItems() = %v, want %v", got, test.want)
			}
		})
	}
}

func TestPacketWrapsAnItem(t *testing.T) {
	t.Parallel()

	setting := item{id: itemNoiseSimple, value: []byte{0x63}}

	if got := hex.EncodeToString(setting.packet()); got != "ff030c0163" {
		t.Errorf("packet() = %s, want ff030c0163", got)
	}
}

func TestPacketEndsWhereItSays(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name string
		data string
		want []item
	}{
		{"more bytes after it", "ff030c0163090101", []item{{0x0C, []byte{0x63}}}},
		{"cut", "ff090c0163", []item{{0x0C, []byte{0x63}}}},
		{"another start", "fe030c0163", nil},
		{"one byte", "ff", nil},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()

			if got := decodePacket(unhex(test.data)); !reflect.DeepEqual(got, test.want) {
				t.Errorf("decodePacket() = %v, want %v", got, test.want)
			}
		})
	}
}

func FuzzItems(f *testing.F) {
	f.Add(unhex("ff0717030105000901"))
	f.Fuzz(func(t *testing.T, data []byte) {
		for _, setting := range append(decodePacket(data), decodeNative(data)...) {
			if len(setting.value) > len(data) {
				t.Errorf("%v is longer than the input", setting)
			}
		}
	})
}
