"""Equalizer curves of each model, and how they are written.

Frequencies are in Hz and gains in dB. On the wire both gain and Q are times 100.
"""

import math
import struct
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Final

CUSTOM: Final = "custom"

_SAMPLE_RATE: Final = 44100


@dataclass(frozen=True, slots=True)
class Band:
    """A peaking filter. Only the QCY H3 Pro has kinds of filters."""

    hz: int
    gain: float
    q: float
    kind: int = 0


@dataclass(frozen=True, slots=True)
class Curve:
    """What the equalizer is set to: a preset by name, or gains of the user."""

    preset: str
    gains: tuple[float, ...]


def _peak(bands: Sequence[Band]) -> tuple[float, int]:
    """Return the highest gain of all bands together, and its frequency."""
    filters = []

    for band in bands:
        if band.gain == 0:
            continue

        omega = 2 * math.pi * band.hz / _SAMPLE_RATE
        alpha = math.sin(omega) / (2 * band.q)
        amplitude = 10 ** (band.gain / 40)
        middle = -2 * math.cos(omega)
        filters.append(
            (
                1 + alpha * amplitude,
                1 - alpha * amplitude,
                1 + alpha / amplitude,
                1 - alpha / amplitude,
                middle,
            )
        )

    highest, at = 0.0, 20

    for hz in range(20, 20001, 5):
        cosine = math.cos(2 * math.pi * hz / _SAMPLE_RATE)
        double = 2 * cosine * cosine - 1
        power = 1.0

        for b0, b2, a0, a2, b1 in filters:
            above = b0 * b0 + b1 * b1 + b2 * b2 + 2 * b1 * (b0 + b2) * cosine
            below = a0 * a0 + b1 * b1 + a2 * a2 + 2 * b1 * (a0 + a2) * cosine
            power *= (above + 2 * b0 * b2 * double) / (below + 2 * a0 * a2 * double)

        gain = 10 * math.log10(power)

        if gain > highest:
            highest, at = gain, hz

    return highest, at


class QcyH3Pro:
    """The QCY H3 Pro: ten bands, each with a kind, after an index."""

    GAIN_LIMIT: Final = 8
    FREQUENCIES: Final = (32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)

    _QS: Final = (0.4, 1.2, 1.5, 1.5, 1.2, 0.8, 1.2, 1.2, 1.2, 1.2)
    _CUSTOM_INDEX: Final = 0xFF
    _CUSTOM_KIND: Final = 0xFF
    _PRESET_FREQUENCIES: Final = (30, 45, 120, 220, 900, 1300, 2800, 6000, 7500, 11000)
    _PRESET_MASTER: Final = -4.0
    _GAIN_ON_WIRE: Final = 1270  # the presets ask for more, and QCY's app cuts it here
    _LOUDEST: Final = 4  # dB over which QCY's app turns the whole curve down
    _LOW_LIMIT_HZ: Final = 1500  # above it the app lets twice as much through

    # Index, gains and Qs. Index 10 also turns the spatial sound on.
    _PRESETS: Final = {
        "default": (
            1,
            (0, -3, -7, -13, 2, -5, 3, 2, -15, -4),
            (0.7, 0.7, 1, 0.7, 1.5, 2, 1.8, 2, 3, 2.5),
        ),
        "pop": (
            2,
            (0, -8, -9, -15, 2, -5, 3, 2, -12, -2),
            (0.5, 0.5, 1, 0.7, 1.5, 2, 1.8, 1, 3, 2.5),
        ),
        "bass": (
            3,
            (0, 3, -5, -10, 2, -7, 0, -2, -15, -6),
            (0.8, 0.7, 1, 0.7, 1.5, 1.5, 1.8, 0.7, 3, 1.5),
        ),
        "rock": (
            4,
            (0, 2, -5, -12, -3, -7, 5, 2, -10, -2),
            (0.7, 0.7, 1, 0.7, 0.5, 1.8, 1, 1, 3, 2.5),
        ),
        "soft": (
            5,
            (0, -5, -7, -15, 2, -5, 3, 1, -15, -4),
            (0.7, 0.5, 1, 0.5, 1.5, 2, 1.8, 2, 2, 2),
        ),
        "classical": (
            6,
            (0, 1, -3, -8, 2, -5, 3, 2, -15, -4),
            (0.7, 0.7, 1, 0.7, 1, 2, 1.8, 2, 3, 2.5),
        ),
        "spatial": (
            10,
            (0, -3, -7, -13, 2, -5, 3, 2, -15, -4),
            (0.7, 0.7, 1, 0.7, 1.5, 2, 1.8, 2, 3, 2.5),
        ),
    }
    PRESETS: Final = tuple(name for name in _PRESETS if name != "spatial")

    @classmethod
    def master_gain(cls, bands: Sequence[Band]) -> float:
        """Return how much to turn a curve down so it does not distort.

        Same sums as QCY's app, so both write the same bytes.
        """
        highest, hz = _peak(bands)
        limit = cls._LOUDEST * (1 if hz < cls._LOW_LIMIT_HZ else 2)
        return min(0.0, limit - highest - 0.5)

    @classmethod
    def encode_preset(cls, name: str) -> bytes:
        """Build the value of the equalizer's item for a preset."""
        index, gains, qs = cls._PRESETS[name]
        bands = [
            Band(hz, gain, q, 2 if i else 0)
            for i, (hz, gain, q) in enumerate(zip(cls._PRESET_FREQUENCIES, gains, qs, strict=True))
        ]
        return cls._encode(index, cls._PRESET_MASTER, bands)

    @classmethod
    def encode_custom(cls, gains: Sequence[float]) -> bytes:
        """Build the value of the equalizer's item for the user's gains."""
        bands = [
            Band(hz, gain, q, cls._CUSTOM_KIND) for hz, gain, q in zip(cls.FREQUENCIES, gains, cls._QS, strict=True)
        ]
        return cls._encode(cls._CUSTOM_INDEX, cls.master_gain(bands), bands)

    @classmethod
    def _encode(cls, index: int, master: float, bands: Sequence[Band]) -> bytes:
        body = b"".join(
            struct.pack(
                "<HhHB",
                band.hz,
                max(-cls._GAIN_ON_WIRE, min(cls._GAIN_ON_WIRE, round(band.gain * 100))),
                round(band.q * 100),
                band.kind,
            )
            for band in bands
        )
        return struct.pack("<Bh", index, round(master * 100)) + body

    @classmethod
    def decode(cls, value: bytes) -> Curve | None:
        """Read the value of the equalizer's item."""
        if len(value) < 3 or (len(value) - 3) % 7:
            return None

        for name, (index, _, _) in cls._PRESETS.items():
            if value[0] == index:
                return Curve(name, ())

        gains = {hz: gain / 100 for hz, gain, _, _ in struct.iter_unpack("<HhHB", value[3:])}
        return Curve(CUSTOM, tuple(gains.get(hz, 0.0) for hz in cls.FREQUENCIES))


class Capsule3ProPlus:
    """The Capsule3 Pro+: six bands of its own tuning, then ten to change."""

    GAIN_LIMIT: Final = 6
    FREQUENCIES: Final = (31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)

    _TUNING: Final = (
        Band(20, -6, 1.1),
        Band(50, -1, 0.5),
        Band(220, -11, 0.6),
        Band(900, 1, 1),
        Band(2800, 5, 0.8),
        Band(8000, -6, 1.8),
    )
    _CUSTOM_Q: Final = 1.8
    _PRESET_Q: Final = 0.8
    _PRESETS: Final = {
        "default": (0, 0, 0, 0, 0, 0, 0, 0, 0, 0),
        "bass": (2, 2, 2, 2, 1, 0, 0, 0, 0, 0),
        "less_bass": (-3, -2, -2, -2, -1, 0, 0, 0, 0, 0),
        "treble": (0, 0, 0, 0, 0, 0, 1, 3, 2, 0),
        "electronic": (1, 2, 3, 2, 0, -1, 0, 2, 2, 0),
        "pop": (-4, -1, 1, 2, 1, 0, -2, -1, -2, 0),
        "classical": (1, 2, 2, 2, 1, -1, -1, -2, -3, 0),
        "rock": (-2, 2, 2, 3, 2, -3, 1, 3, 2, 0),
        "folk": (-1, -3, -1, -1, 0, 1, 1, -2, -3, 0),
        "acg": (1, 2, 2, 2, 1, 1, 3, -1, -2, 3),
        "hifi": (1, 2, 3, -5, 2, 1, 2, -1, 1, 3),
        "voice": (-12, -12, 1, 2, 1, 1, 2, 4, -12, -12),
    }
    PRESETS: Final = tuple(_PRESETS)

    @classmethod
    def encode_preset(cls, name: str) -> bytes:
        """Build what is written to the equalizer for a preset."""
        q = cls._CUSTOM_Q if name == "default" else cls._PRESET_Q
        return cls._encode(cls._PRESETS[name], q)

    @classmethod
    def encode_custom(cls, gains: Sequence[float]) -> bytes:
        """Build what is written to the equalizer for the user's gains."""
        return cls._encode(gains, cls._CUSTOM_Q)

    @classmethod
    def _encode(cls, gains: Sequence[float], q: float) -> bytes:
        own = [Band(hz, gain, q) for hz, gain in zip(cls.FREQUENCIES, gains, strict=True)]
        # The index and the master gain, both 0 in SOUNDPEATS' app.
        return bytes(3) + b"".join(
            struct.pack("<HhH", band.hz, round(band.gain * 100), round(band.q * 100)) for band in (*cls._TUNING, *own)
        )

    @classmethod
    def decode(cls, value: bytes) -> Curve | None:
        """Read the equalizer, or nothing for a curve that is not one of these."""
        for name in cls._PRESETS:
            if value == cls.encode_preset(name):
                return Curve(name, ())

        tuning = 3 + 6 * len(cls._TUNING)

        if value[:tuning] != cls.encode_custom((0,) * 10)[:tuning]:
            return None

        bands = list(struct.iter_unpack("<HhH", value[tuning:]))

        if tuple(hz for hz, _, _ in bands) != cls.FREQUENCIES:
            return None

        return Curve(CUSTOM, tuple(gain / 100 for _, gain, _ in bands))
