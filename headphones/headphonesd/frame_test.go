package main

import (
	"bytes"
	"encoding/hex"
	"reflect"
	"testing"
)

const (
	// The first command to a QCY H3 Pro, and a short answer.
	greetingBytes = "fedcbac003000601ffffffff00ef"
	answerBytes   = "fedcba00c000030007" + "00ef"
)

func TestFrameEncodesTheFirstCommand(t *testing.T) {
	t.Parallel()

	message := frame{flags: 0xC0, opcode: 0x03, payload: []byte{1, 0xFF, 0xFF, 0xFF, 0xFF, 0}}

	if got := hex.EncodeToString(message.encode()); got != greetingBytes {
		t.Errorf("encode() = %s, want %s", got, greetingBytes)
	}
}

func TestFramesArriveCutAndJoined(t *testing.T) {
	t.Parallel()

	want := []frame{
		{flags: 0xC0, opcode: 0x03, payload: []byte{1, 0xFF, 0xFF, 0xFF, 0xFF, 0}},
		{flags: 0, opcode: 0xC0, payload: []byte{0, 7, 0}},
	}

	tests := []struct {
		name   string
		stream string
	}{
		{"joined", greetingBytes + answerBytes},
		{"noise before", "00fefedc" + greetingBytes + answerBytes},
		{"wrong end", "fedcba00000001aabb" + greetingBytes + answerBytes},
		{"impossible length", "fedcba0000ffff" + greetingBytes + answerBytes},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()

			stream := unhex(test.stream)

			for size := 1; size <= len(stream); size++ {
				if got := feedInPieces(stream, size); !reflect.DeepEqual(got, want) {
					t.Fatalf("in pieces of %d: %v, want %v", size, got, want)
				}
			}
		})
	}
}

func feedInPieces(stream []byte, size int) []frame {
	var (
		decoder frameDecoder
		frames  []frame
	)

	for len(stream) > 0 {
		end := min(size, len(stream))
		frames = append(frames, decoder.feed(stream[:end])...)
		stream = stream[end:]
	}

	return frames
}

// FuzzFrames checks that no input breaks the reader, that the pieces do not matter, and that it never holds more than
// one frame.
func FuzzFrames(f *testing.F) {
	f.Add(unhex(greetingBytes+answerBytes), 3)
	f.Add(unhex("fedcba0000ffff"), 1)
	f.Add(unhex("fedcfedcbafedcba"), 2)

	f.Fuzz(func(t *testing.T, stream []byte, size int) {
		var decoder frameDecoder

		whole := decoder.feed(stream)

		if held := len(decoder.buffer); held > frameHeaderSize+maxPayloadSize {
			t.Errorf("it holds %d bytes", held)
		}

		if got := feedInPieces(stream, max(1, size)); !reflect.DeepEqual(got, whole) {
			t.Errorf("in pieces of %d: %v, want %v", size, got, whole)
		}

		for _, message := range whole {
			if !bytes.Contains(stream, message.encode()) {
				t.Errorf("%v is not in the input", message)
			}
		}
	})
}
