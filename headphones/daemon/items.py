"""QCY's settings: records of an id, a length and a value.

The same ids and values travel in JieLi's custom command and, after `FF` and a
length, in the packets of the other chips.
"""

from collections.abc import Iterator
from typing import Final

GAME: Final = 0x09
NOISE_SIMPLE: Final = 0x0C
TOUCH_OFF: Final = 0x10
POWER_OFF_TIMER: Final = 0x14
NOISE: Final = 0x17
LANGUAGE: Final = 0x19
PROMPT_VOLUME: Final = 0x1D
IDLE_POWER_OFF: Final = 0x1F
EQUALIZER: Final = 0x22
LDAC: Final = 0x23
TWO_DEVICES: Final = 0x24
SPATIAL: Final = 0x2D
REQUEST: Final = 0xFE

_PACKET_MARK: Final = 0xFF


def encode(item: int, value: bytes) -> bytes:
    """Build one record."""
    return bytes((item, len(value))) + value


def decode(data: bytes) -> Iterator[tuple[int, bytes]]:
    """Yield the records of `data`, up to the first that is cut."""
    at = 0

    while at + 2 <= len(data):
        item, size = data[at : at + 2]
        value = data[at + 2 : at + 2 + size]

        if len(value) < size:
            return

        yield item, value
        at += 2 + size


def encode_packet(item: int, value: bytes) -> bytes:
    """Build a packet with one record."""
    record = encode(item, value)
    return bytes((_PACKET_MARK, len(record))) + record


def decode_packet(packet: bytes) -> dict[int, bytes]:
    """Return the records of a packet, or nothing when it is not one."""
    if len(packet) < 2 or packet[0] != _PACKET_MARK:
        return {}

    return dict(decode(packet[2 : 2 + packet[1]]))
