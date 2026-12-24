"""The SOUNDPEATS Capsule3 Pro+, over the GATT service QCY gave it."""

import asyncio
import logging
from collections.abc import Callable
from typing import Any, ClassVar, Final

import items
from bluez import BlueZ
from equalizer import CUSTOM, Capsule3ProPlus
from errors import LinkError, RefusedError, WrongModelError
from headset import (
    OnChange,
    State,
    as_choice,
    as_gains,
    as_switch,
    battery_level,
    describe_equalizer,
)
from links import GattLink

NAME: Final = "SOUNDPEATS Capsule3 Pro+"

_SERVICE: Final = 0xA001
_COMPANY: Final = 0x522C

_VERSION: Final = 0x0007
_BATTERY: Final = 0x0008
_EQUALIZER: Final = 0x000B
_KEYS: Final = 0x000D
_COMMAND: Final = 0x1001
_SETTINGS: Final = 0x1002

_FIRMWARE: Final = "SPTS04PRO"
_FAMILY: Final = ("SPTS04", "QCYTS04")

_SETTLE: Final = 0.6
_READS: Final = 3

_ON: Final = 1
_OFF: Final = 2
# The value of each noise mode, in the short item and in the one with scenes.
# Which of the two the firmware has is known once it reports one of them.
_NOISE_SIMPLE: Final = {"anc": b"\x63", "transparency": b"\xa5", "off": b"\x02"}
_NOISE: Final = {
    "anc": b"\x01\x05\x00",
    "transparency": b"\x03\x01\x04",
    "off": b"\x02\x00\x00",
}

_KEY_SLOTS: Final = {
    "left_tap": 1,
    "right_tap": 2,
    "left_double": 3,
    "right_double": 4,
    "left_triple": 5,
    "right_triple": 6,
    "left_hold": 9,
    "right_hold": 10,
}
_FUNCTIONS: Final = {
    "none": 0,
    "play": 1,
    "previous": 2,
    "next": 3,
    "assistant": 4,
    "volume_up": 5,
    "volume_down": 6,
    "game": 7,
    "noise": 11,
}

logger = logging.getLogger(__name__)


class Capsule:
    """An open session with a Capsule3 Pro+."""

    features: ClassVar[State] = {
        "scenes": {},
        "equalizer": describe_equalizer(Capsule3ProPlus),
        "keys": list(_KEY_SLOTS),
        "functions": list(_FUNCTIONS),
    }

    def __init__(self, gatt: GattLink, on_change: OnChange) -> None:
        self.state: State = {}
        self._gatt = gatt
        self._on_change = on_change
        self._noise_item = items.NOISE_SIMPLE
        self._turn = asyncio.Lock()
        self._told = asyncio.Event()

    @classmethod
    async def open(cls, bluez: BlueZ, audio: str, on_change: OnChange) -> Capsule:
        """Connect to the earbuds whose audio side is `audio`."""
        gatt = await GattLink.open(bluez, audio, _SERVICE, _COMPANY, (NAME,))
        session = cls(gatt, on_change)

        try:
            await session.start()
        except BaseException:
            await session.close()
            raise

        return session

    async def start(self) -> None:
        """Check the model and follow what the earbuds announce.

        Raises:
            WrongModelError: If the firmware is not one of this family.
        """
        version = (await self._gatt.read(_VERSION)).decode("ascii", "replace")

        if not version.startswith(_FAMILY):
            raise WrongModelError(f"firmware {version!r}")

        self.state["firmware"] = version.strip("\0")
        await self._gatt.notify(_SETTINGS, self._take_settings)
        await self._gatt.notify(_BATTERY, self._take_battery)

    @property
    def restarts(self) -> set[str]:
        """Settings that now make the earbuds restart when changed."""
        return {"ldac", "two_devices"}

    async def load(self) -> None:
        """Read everything."""
        async with self._turn:
            await self._read(_BATTERY, self._take_battery)
            await self._read(_SETTINGS, self._take_settings)

            if "noise" not in self.state:
                await self._request(items.NOISE_SIMPLE)
                await self._request(items.NOISE)

            await self._request(items.LDAC)
            await self._request(items.TWO_DEVICES)
            await self._read(_KEYS, self._take_keys)

            if self.state["firmware"].startswith(_FIRMWARE):
                await self._read(_EQUALIZER, self._take_equalizer)

    async def refresh(self) -> None:
        """Read what may have changed without an announcement."""
        async with self._turn:
            await self._read(_BATTERY, self._take_battery)
            await self._read(_SETTINGS, self._take_settings)

    async def apply(self, key: str, value: Any) -> None:
        """Change a setting, and leave in `state` what the earbuds took."""
        async with self._turn:
            match key:
                case "noise":
                    await self._apply_noise(value)
                case "game":
                    await self._apply_switch(key, items.GAME, as_switch(value))
                case "touch":
                    # The item says whether touch is off.
                    code = _OFF if as_switch(value) else _ON
                    await self._send(items.TOUCH_OFF, bytes((code,)))
                    await self._confirm(key, value)
                case "ldac" | "two_devices":
                    await self._apply_exclusive(key, as_switch(value))
                case "key":
                    await self._apply_key(value)
                case "equalizer":
                    await self._apply_equalizer(value)
                case _:
                    as_choice(key, {})

    async def wait_closed(self) -> None:
        """Wait for the end of the connection."""
        await self._gatt.closed.wait()

    async def close(self) -> None:
        """End the session."""
        await self._gatt.close()

    async def _apply_noise(self, value: Any) -> None:
        codes = _NOISE if self._noise_item == items.NOISE else _NOISE_SIMPLE
        mode = value.get("mode")
        await self._send(self._noise_item, as_choice(mode, codes))
        await self._confirm("noise", {"mode": mode})

    async def _apply_switch(self, key: str, item: int, is_on: bool) -> None:
        await self._send(item, bytes((_ON if is_on else _OFF,)))
        await self._confirm(key, is_on)

    async def _apply_exclusive(self, key: str, is_on: bool) -> None:
        """Set LDAC or the second device, of which the earbuds allow only one.

        Like SOUNDPEATS' app, it sends the other one first, with the opposite value.
        """
        if key == "ldac" and not is_on:
            await self._send(items.LDAC, b"\x00")
        else:
            first, second = items.LDAC, items.TWO_DEVICES

            if key == "ldac":
                first, second = second, first

            await self._send(first, bytes((not is_on,)))
            await asyncio.sleep(_SETTLE)
            await self._send(second, bytes((is_on,)))

        await asyncio.sleep(_SETTLE)
        await self._request(items.LDAC)
        await self._request(items.TWO_DEVICES)

    async def _apply_key(self, value: Any) -> None:
        slot, function = value.get("slot"), value.get("function")
        pair = bytes((as_choice(slot, _KEY_SLOTS), as_choice(function, _FUNCTIONS)))
        await self._gatt.write(_KEYS, pair)
        await asyncio.sleep(_SETTLE)
        await self._read(_KEYS, self._take_keys)

        if self.state.get("keys", {}).get(slot) != function:
            raise RefusedError("the earbuds kept the earlier function")

    async def _apply_equalizer(self, value: Any) -> None:
        if "equalizer" not in self.state:
            raise RefusedError("the equalizer is only known for the Capsule3 Pro+")

        if value.get("preset") == CUSTOM:
            gains = as_gains(value.get("gains"), Capsule3ProPlus)
            curve = Capsule3ProPlus.encode_custom(gains)
        else:
            names = {name: name for name in Capsule3ProPlus.PRESETS}
            curve = Capsule3ProPlus.encode_preset(as_choice(value.get("preset"), names))

        await self._gatt.write(_EQUALIZER, curve)
        # Not read back: SOUNDPEATS' app does not trust the answer either.
        self._take_equalizer(curve)

    async def _send(self, item: int, value: bytes) -> None:
        self._told.clear()
        await self._gatt.write(_COMMAND, items.encode_packet(item, value))

    async def _confirm(self, key: str, value: Any) -> None:
        """Wait for a setting to have a value.

        Raises:
            RefusedError: If the earbuds go on with another one.
        """
        for _ in range(_READS):
            await self._wait_told()

            if self.state.get(key) == value:
                return

            await self._read(_SETTINGS, self._take_settings)

            if self.state.get(key) == value:
                return

        raise RefusedError(f"the earbuds did not take {key}")

    async def _request(self, item: int) -> None:
        """Ask for an item that the settings leave out. It comes as a notification."""
        await self._send(items.REQUEST, bytes((item,)))
        await self._wait_told()

    async def _wait_told(self) -> None:
        try:
            async with asyncio.timeout(_SETTLE):
                await self._told.wait()
        except TimeoutError:
            logger.debug("no notification")

    async def _read(self, short: int, take: Callable[[bytes], None]) -> None:
        if not self._gatt.has(short):
            return

        try:
            take(await self._gatt.read(short))
        except LinkError as error:
            if self._gatt.closed.is_set():
                raise

            logger.warning("characteristic %04x: %s", short, error)

    def _take_battery(self, value: bytes) -> None:
        if len(value) >= 3:
            sides = zip(("left", "right", "case"), value[:3], strict=True)
            self.state["battery"] = {side: battery_level(byte) for side, byte in sides}
            self._on_change()

    def _take_settings(self, packet: bytes) -> None:
        for item, value in items.decode_packet(packet).items():
            if value:
                self._take_item(item, value)

        self._told.set()
        self._on_change()

    def _take_item(self, item: int, value: bytes) -> None:
        match item:
            case items.NOISE_SIMPLE:
                self._noise_item = item
                # Other models of the family have more than one value per mode.
                is_transparency = value[0] >> 4 == 0xA
                mode = "transparency" if is_transparency else "anc"
                self.state["noise"] = {"mode": "off" if value[0] == _OFF else mode}
            case items.NOISE:
                self._noise_item = item
                mode = {1: "anc", 3: "transparency"}.get(value[0], "off")
                self.state["noise"] = {"mode": mode}
            case items.GAME:
                self.state["game"] = value[0] == _ON
            case items.TOUCH_OFF:
                self.state["touch"] = value[0] != _ON
            case items.LDAC:
                self.state["ldac"] = value[0] == _ON
            case items.TWO_DEVICES:
                self.state["two_devices"] = value[0] == _ON

    def _take_keys(self, value: bytes) -> None:
        slots = {code: name for name, code in _KEY_SLOTS.items()}
        functions = {code: name for name, code in _FUNCTIONS.items()}
        self.state["keys"] = {
            slots[slot]: functions[function]
            for slot, function in zip(value[::2], value[1::2], strict=False)
            if slot in slots and function in functions
        }
        self._on_change()

    def _take_equalizer(self, value: bytes) -> None:
        curve = Capsule3ProPlus.decode(value)
        self.state["equalizer"] = {
            "preset": curve.preset if curve else None,
            "gains": list(curve.gains) if curve else [],
        }
        self._on_change()
