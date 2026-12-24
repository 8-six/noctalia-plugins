"""What the sessions of all models share."""

from collections.abc import Callable, Mapping
from typing import Any, ClassVar, Final, Protocol

from errors import RefusedError

type State = dict[str, Any]

NOISE_MODES: Final = ("anc", "transparency", "off")


class Equalizer(Protocol):
    """An equalizer of `equalizer.py`."""

    GAIN_LIMIT: int
    FREQUENCIES: tuple[int, ...]
    PRESETS: tuple[str, ...]


class Headset(Protocol):
    """An open session with the controls of one pair of headphones.

    Attributes:
        features: What the panel must know to offer the settings.
        state: What the headphones said. A setting that is not in it is one that
            they do not have.
    """

    features: ClassVar[State]
    state: State

    @property
    def restarts(self) -> set[str]:
        """Settings that now make the headphones restart when changed."""

    async def load(self) -> None:
        """Read everything."""

    async def refresh(self) -> None:
        """Read what changes without an announcement, such as the battery."""

    async def apply(self, key: str, value: Any) -> None:
        """Change a setting, and leave in `state` what the headphones took."""

    async def wait_closed(self) -> None:
        """Wait for the end of the connection."""

    async def close(self) -> None:
        """End the session."""


type OnChange = Callable[[], None]


def battery_level(byte: int) -> dict[str, Any] | None:
    """Read a level, whose top bit says it is charging. 0 means not there."""
    level = byte & 0x7F
    return {"level": level, "charging": byte > 0x7F} if 0 < level <= 100 else None


def as_choice[T](value: Any, choices: Mapping[Any, T]) -> T:
    """Return what `value` stands for, or refuse it."""
    if isinstance(value, (str, int)) and value in choices:
        return choices[value]

    raise RefusedError(f"{value!r} is not one of {', '.join(map(str, choices))}")


def as_switch(value: Any) -> bool:
    """Return a boolean, or refuse the value."""
    if isinstance(value, bool):
        return value

    raise RefusedError(f"{value!r} is neither on nor off")


def as_number(value: Any, low: int, high: int) -> int:
    """Return a whole number within limits, or refuse the value."""
    if isinstance(value, int) and not isinstance(value, bool) and low <= value <= high:
        return value

    raise RefusedError(f"{value!r} is not between {low} and {high}")


def as_gains(value: Any, equalizer: type[Equalizer]) -> list[float]:
    """Return one gain per band within limits, or refuse the value."""
    limit = equalizer.GAIN_LIMIT

    if (
        isinstance(value, list)
        and len(value) == len(equalizer.FREQUENCIES)
        and all(isinstance(gain, (int, float)) and abs(gain) <= limit for gain in value)
    ):
        return value

    raise RefusedError(f"the equalizer takes a gain up to {limit} dB for each band")


def describe_equalizer(equalizer: type[Equalizer]) -> State:
    """Return what the panel must know to draw an equalizer."""
    return {
        "limit": equalizer.GAIN_LIMIT,
        "frequencies": list(equalizer.FREQUENCIES),
        "presets": list(equalizer.PRESETS),
    }
