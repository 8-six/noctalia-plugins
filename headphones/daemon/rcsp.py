"""Frames of RCSP, the protocol of JieLi's chips.

A frame is `FE DC BA`, flags, opcode, a big-endian length, the payload and `EF`.
"""

from collections.abc import Iterator
from dataclasses import dataclass
from typing import Final

HEAD: Final = b"\xfe\xdc\xba"
TAIL: Final = 0xEF
HEADER_SIZE: Final = 7
MAX_PAYLOAD: Final = 1024

_COMMAND: Final = 0x80
_WANTS_REPLY: Final = 0x40


@dataclass(frozen=True, slots=True)
class Frame:
    """One frame from the headphones."""

    flags: int
    opcode: int
    payload: bytes

    @property
    def is_command(self) -> bool:
        """Whether the headphones started this, instead of answering."""
        return bool(self.flags & _COMMAND)

    @property
    def wants_reply(self) -> bool:
        """Whether the headphones repeat it until they get a reply."""
        return bool(self.flags & _WANTS_REPLY)


def _encode(flags: int, opcode: int, payload: bytes) -> bytes:
    size = len(payload).to_bytes(2, "big")
    return HEAD + bytes((flags, opcode)) + size + payload + bytes((TAIL,))


def encode_command(opcode: int, serial: int, params: bytes = b"") -> bytes:
    """Build a command that asks for a reply."""
    return _encode(_COMMAND | _WANTS_REPLY, opcode, bytes((serial,)) + params)


def encode_reply(opcode: int, serial: int) -> bytes:
    """Build the reply that accepts a command of the headphones."""
    return _encode(0, opcode, bytes((0, serial)))


class Decoder:
    """Finds frames in bytes that arrive cut or joined at any place."""

    def __init__(self) -> None:
        self._buffer = bytearray()

    def feed(self, data: bytes) -> Iterator[Frame]:
        """Add received bytes and yield every frame that is now complete."""
        self._buffer += data

        while (start := self._buffer.find(HEAD)) >= 0:
            del self._buffer[:start]

            if len(self._buffer) < HEADER_SIZE:
                return

            size = int.from_bytes(self._buffer[5:7], "big")
            end = HEADER_SIZE + size

            if size <= MAX_PAYLOAD and len(self._buffer) <= end:
                return

            if size > MAX_PAYLOAD or self._buffer[end] != TAIL:
                del self._buffer[:1]
                continue

            flags, opcode = self._buffer[3:5]
            payload = bytes(self._buffer[HEADER_SIZE:end])
            del self._buffer[: end + 1]
            yield Frame(flags, opcode, payload)

        # The start of a frame may be cut in the middle of its mark.
        del self._buffer[: -len(HEAD) + 1]
