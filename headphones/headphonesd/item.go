package main

// The settings of QCY's headphones: records of an id, a length and a value. The ids and values are the same in JieLi's
// custom command and, after FF and a length, in the packets of the other chips.
const (
	itemGame          = 0x09
	itemNoiseSimple   = 0x0C
	itemTouchOff      = 0x10
	itemPowerOffTimer = 0x14
	itemNoise         = 0x17
	itemLanguage      = 0x19
	itemPromptVolume  = 0x1D
	itemIdlePowerOff  = 0x1F
	itemEqualizer     = 0x22
	itemLDAC          = 0x23
	itemTwoDevices    = 0x24
	itemSpatial       = 0x2D
	itemRequest       = 0xFE

	itemHeaderSize = 2
	packetMark     = 0xFF
)

type item struct {
	id    byte
	value []byte
}

func (record item) encode() []byte {
	return append([]byte{record.id, byte(len(record.value))}, record.value...)
}

// packet wraps the item for the chips that are not JieLi's.
func (record item) packet() []byte {
	encoded := record.encode()

	return append([]byte{packetMark, byte(len(encoded))}, encoded...)
}

// decodeItems returns the items up to the first that is empty or cut.
func decodeItems(data []byte) []item {
	var items []item

	for len(data) > itemHeaderSize {
		end := itemHeaderSize + int(data[1])
		if end == itemHeaderSize || end > len(data) {
			break
		}

		items = append(items, item{id: data[0], value: data[itemHeaderSize:end]})
		data = data[end:]
	}

	return items
}

func decodePacket(packet []byte) []item {
	if len(packet) < itemHeaderSize || packet[0] != packetMark {
		return nil
	}

	return decodeItems(packet[itemHeaderSize:min(len(packet), itemHeaderSize+int(packet[1]))])
}
