package main

import (
	"bytes"
	"encoding/binary"
)

const (
	frameHeaderSize = 7
	frameTail       = 0xEF
	maxPayloadSize  = 1024

	flagCommand    = 0x80
	flagWantsReply = 0x40
)

// frame is one message of RCSP, the protocol of JieLi's chips: FE DC BA, flags, opcode, a big-endian length, the
// payload and EF.
type frame struct {
	flags   byte
	opcode  byte
	payload []byte
}

func frameHead() []byte {
	return []byte{0xFE, 0xDC, 0xBA}
}

func (message frame) encode() []byte {
	encoded := append(frameHead(), message.flags, message.opcode)
	encoded = binary.BigEndian.AppendUint16(encoded, uint16(len(message.payload))) //nolint:gosec // A few bytes.
	encoded = append(encoded, message.payload...)

	return append(encoded, frameTail)
}

func (message frame) isCommand() bool {
	return message.flags&flagCommand != 0
}

// wantsReply says whether the headphones repeat the command until it is answered.
func (message frame) wantsReply() bool {
	return message.flags&flagWantsReply != 0
}

// frameDecoder finds frames in bytes that arrive cut or joined at any place.
type frameDecoder struct {
	buffer []byte
}

func (decoder *frameDecoder) feed(data []byte) []frame {
	var frames []frame

	decoder.buffer = append(decoder.buffer, data...)

	for {
		start := bytes.Index(decoder.buffer, frameHead())
		if start < 0 {
			// The mark itself may be cut.
			decoder.buffer = decoder.buffer[max(0, len(decoder.buffer)-len(frameHead())+1):]

			return frames
		}

		decoder.buffer = decoder.buffer[start:]

		if len(decoder.buffer) < frameHeaderSize {
			return frames
		}

		end := frameHeaderSize + int(binary.BigEndian.Uint16(decoder.buffer[len(frameHead())+2:]))
		isPlausible := end <= frameHeaderSize+maxPayloadSize

		if isPlausible && len(decoder.buffer) <= end {
			return frames
		}

		if !isPlausible || decoder.buffer[end] != frameTail {
			decoder.buffer = decoder.buffer[1:]

			continue
		}

		frames = append(frames, frame{
			flags:   decoder.buffer[len(frameHead())],
			opcode:  decoder.buffer[len(frameHead())+1],
			payload: bytes.Clone(decoder.buffer[frameHeaderSize:end]),
		})
		decoder.buffer = decoder.buffer[end+1:]
	}
}
