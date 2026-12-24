"""The QCY H3 Pro, over the serial port or the GATT service of its JieLi chip."""

import asyncio
import contextlib
import logging
from collections.abc import Callable, Iterator
from typing import Any, ClassVar, Final, Protocol

import items
import rcsp
from bluez import DEVICE, BlueZ
from equalizer import CUSTOM, QcyH3Pro
from errors import HeadsetError, LinkError, SilentError, WrongModelError
from headset import (
    OnChange,
    State,
    as_choice,
    as_gains,
    as_number,
    as_switch,
    battery_level,
    describe_equalizer,
)
from links import GattLink, GattSerial, SerialLink

NAME: Final = "QCY H3 Pro"

_SERIAL_CHANNEL: Final = 1
_SERVICE: Final = 0xA002
_WRITE: Final = 0x0001
_NOTIFY: Final = 0x0002
_COMPANY: Final = 0x521C
_PRODUCT: Final = bytes.fromhex("1c524177")

_REPLY_TIMEOUT: Final = 2.0
_TRIES: Final = 3

_TARGET: Final = 0x03
_SET: Final = 0xC0
_GET: Final = 0xC1
_REREAD: Final = 0xC4
_CUSTOM: Final = 0xFF

_EVERYTHING: Final = b"\xff\xff\xff\xff"
_BATTERY: Final = 0
_KEYS: Final = 2
_GAME: Final = 5
_BALANCE: Final = 12

_PRODUCT_TYPE: Final = 0x0A
_FIRMWARE_TYPE: Final = 0x05

_SCENES: Final = {"adaptive": 5, "noise": 1, "travel": 2, "indoor": 3, "wind": 4}
_LEVELS: Final = 3
_SCENES_WITH_LEVEL: Final = ("noise", "travel", "indoor")
_OFF: Final = b"\x02\x00\x00"
_TRANSPARENCY: Final = b"\x03\x01\x04"

_KEY_SLOTS: Final = {
    "minus_tap": (3, 1),
    "plus_tap": (5, 1),
    "minus_hold": (3, 5),
    "plus_hold": (5, 5),
    "multi_tap": (7, 1),
    "multi_double": (7, 2),
    "multi_triple": (7, 3),
    "multi_quadruple": (7, 4),
    "multi_hold": (7, 5),
}
_FUNCTIONS: Final = {
    "none": 0x7F,
    "play": 1,
    "previous": 2,
    "next": 3,
    "assistant": 4,
    "volume_up": 5,
    "volume_down": 6,
    "game": 7,
    "noise": 11,
}
_LANGUAGES: Final = {"en": b"JL00", "zh": b"JL01"}
_PROMPT_VOLUMES: Final = {3: 3, 5: 5, 8: 8}
_NEVER: Final = 0xFFFF
_IDLE_MINUTES: Final = {0: _NEVER, 5: 5, 10: 10, 30: 30, 60: 60}
_LONGEST_TIMER: Final = 720

_CUSTOM_ITEMS: Final = (
    items.NOISE,
    items.EQUALIZER,
    items.LDAC,
    items.TWO_DEVICES,
    items.SPATIAL,
    items.PROMPT_VOLUME,
    items.IDLE_POWER_OFF,
    items.POWER_OFF_TIMER,
    items.LANGUAGE,
)
_RESTARTING: Final = {
    "ldac": items.LDAC,
    "two_devices": items.TWO_DEVICES,
}

logger = logging.getLogger(__name__)


class Transport(Protocol):
    """A serial port, real or over GATT."""

    closed: asyncio.Event

    async def start(self, on_bytes: Callable[[bytes], None]) -> None:
        """Hand every received piece to `on_bytes`."""

    async def write(self, data: bytes) -> None:
        """Send a frame."""

    async def close(self) -> None:
        """End the connection."""


class H3Pro:
    """An open session with a QCY H3 Pro."""

    features: ClassVar[State] = {
        "scenes": {scene: _LEVELS if scene in _SCENES_WITH_LEVEL else 0 for scene in _SCENES},
        "equalizer": describe_equalizer(QcyH3Pro),
        "keys": list(_KEY_SLOTS),
        "functions": list(_FUNCTIONS),
        "languages": list(_LANGUAGES),
        "prompt_volumes": list(_PROMPT_VOLUMES),
        "idle_power_off": list(_IDLE_MINUTES),
        "timer_limit": _LONGEST_TIMER,
    }

    def __init__(self, transport: Transport, on_change: OnChange) -> None:
        self.state: State = {}
        self._transport = transport
        self._on_change = on_change
        self._decoder = rcsp.Decoder()
        self._serial = 0
        self._turn = asyncio.Lock()
        self._waiting: tuple[int, int, asyncio.Future[bytes]] | None = None
        self._commands: asyncio.Queue[rcsp.Frame] = asyncio.Queue()
        self._attending: asyncio.Task[None] | None = None

    @classmethod
    async def open(cls, bluez: BlueZ, audio: str, on_change: OnChange) -> H3Pro:
        """Connect to the headphones whose audio side is `audio`.

        The serial port goes first. It shares the radio link of the audio, while GATT
        adds a second one, during which owners heard crackling.
        """
        address = bluez.get(audio, DEVICE)["Address"]

        try:
            port = await SerialLink.open(address, _SERIAL_CHANNEL)
            return await cls._greet(port, on_change)
        except (LinkError, SilentError) as error:
            logger.info("no serial port, trying GATT: %s", error)

        gatt = await GattLink.open(bluez, audio, _SERVICE, _COMPANY, (NAME,))
        return await cls._greet(GattSerial(gatt, _WRITE, _NOTIFY), on_change)

    @classmethod
    async def _greet(cls, transport: Transport, on_change: OnChange) -> H3Pro:
        session = cls(transport, on_change)

        try:
            await session.start()
        except BaseException:
            await session.close()
            raise

        return session

    async def start(self) -> None:
        """Introduce the computer. Before this the headphones answer nothing else.

        Raises:
            WrongModelError: If they are not a QCY H3 Pro.
        """
        await self._transport.start(self._on_bytes)
        self._attending = asyncio.create_task(self._attend())
        target = dict(_typed(await self._ask(_TARGET, _EVERYTHING + b"\x00")))

        if not target.get(_PRODUCT_TYPE, b"").startswith(_PRODUCT):
            raise WrongModelError(f"product {target.get(_PRODUCT_TYPE, b'').hex()}")

        if firmware := target.get(_FIRMWARE_TYPE):
            self.state["firmware"] = ".".join(firmware.hex())

    @property
    def restarts(self) -> set[str]:
        """Settings that now make the headphones restart when changed."""
        leaves_spatial = {"equalizer"} if self.state.get("spatial") else set()
        return {*_RESTARTING, "spatial", *leaves_spatial}

    async def load(self) -> None:
        """Read everything."""
        await self._read_native()

        for item in _CUSTOM_ITEMS:
            try:
                await self._read_custom(item)
            except SilentError:
                logger.info("item %02x is silent", item)

    async def refresh(self) -> None:
        """Read what changes without an announcement, such as the battery."""
        await self._read_native()

        if self.state.get("timer", {}).get("minutes"):
            await self._read_custom(items.POWER_OFF_TIMER)

    async def apply(self, key: str, value: Any) -> None:
        """Change a setting, and leave in `state` what the headphones took."""
        match key:
            case "noise":
                await self._write_custom(items.NOISE, self._encode_noise(value))
            case "equalizer":
                await self._apply_equalizer(value)
            case "spatial":
                name = "spatial" if as_switch(value) else "default"
                await self._restart_with(items.EQUALIZER, QcyH3Pro.encode_preset(name))
            case "ldac" | "two_devices":
                switch = bytes((as_switch(value),))
                await self._restart_with(_RESTARTING[key], switch)
            case "game":
                await self._write_native(_GAME, bytes((2 if as_switch(value) else 1,)))
            case "balance":
                await self._write_native(_BALANCE, bytes((as_number(value, 0, 100),)))
            case "key":
                slot = as_choice(value.get("slot"), _KEY_SLOTS)
                function = as_choice(value.get("function"), _FUNCTIONS)
                await self._write_native(_KEYS, bytes((*slot, function)))
            case "prompt_volume":
                volume = as_choice(value, _PROMPT_VOLUMES)
                await self._write_custom(items.PROMPT_VOLUME, bytes((volume, 0)))
            case "idle_power_off":
                minutes = as_choice(value, _IDLE_MINUTES).to_bytes(2, "little")
                await self._write_custom(items.IDLE_POWER_OFF, minutes)
            case "timer":
                minutes = as_number(value, 0, _LONGEST_TIMER) or _NEVER
                await self._write_custom(items.POWER_OFF_TIMER, minutes.to_bytes(2, "little") + bytes(2))
            case "language":
                language = as_choice(value, _LANGUAGES)
                await self._write_custom(items.LANGUAGE, language)
            case _:
                as_choice(key, {})

    async def wait_closed(self) -> None:
        """Wait for the end of the connection."""
        await self._transport.closed.wait()

    async def close(self) -> None:
        """End the session."""
        if self._attending:
            self._attending.cancel()

            with contextlib.suppress(asyncio.CancelledError):
                await self._attending

        await self._transport.close()

    def _encode_noise(self, value: Any) -> bytes:
        mode = as_choice(value.get("mode"), {"off": _OFF, "transparency": _TRANSPARENCY, "anc": b""})

        if mode:
            return mode

        scene = value.get("scene", "adaptive")
        level = as_number(value.get("level", 0), 0, _LEVELS - 1)
        code = as_choice(scene, _SCENES)
        return bytes((1, code, level if scene in _SCENES_WITH_LEVEL else 0))

    async def _apply_equalizer(self, value: Any) -> None:
        if value.get("preset") == CUSTOM:
            curve = QcyH3Pro.encode_custom(as_gains(value.get("gains"), QcyH3Pro))
        else:
            names = {name: name for name in QcyH3Pro.PRESETS}
            curve = QcyH3Pro.encode_preset(as_choice(value.get("preset"), names))

        if "equalizer" in self.restarts:
            await self._restart_with(items.EQUALIZER, curve)
        else:
            await self._write_custom(items.EQUALIZER, curve)

    async def _write_native(self, kind: int, value: bytes) -> None:
        await self._ask(_SET, bytes((1 + len(value), kind)) + value)
        await self._read_native()

    async def _write_custom(self, item: int, value: bytes) -> None:
        await self._ask(_CUSTOM, items.encode(item, value))
        await self._read_custom(item)

    async def _restart_with(self, item: int, value: bytes) -> None:
        # They may restart before they answer. The next session reads the result.
        with contextlib.suppress(HeadsetError):
            await self._ask(_CUSTOM, items.encode(item, value), tries=1)

    async def _read_native(self) -> None:
        for kind, value in _typed(await self._ask(_GET, _EVERYTHING)):
            self._take_native(kind, value)

        self._on_change()

    async def _read_custom(self, item: int) -> None:
        request = items.encode(items.REQUEST, bytes((item,)))
        self._take_custom(await self._ask(_CUSTOM, request))

    async def _ask(self, opcode: int, params: bytes, tries: int = _TRIES) -> bytes:
        """Send a command until it is answered, and return the data of the answer."""
        async with self._turn:
            for _ in range(tries):
                self._serial = (self._serial + 1) % 256
                reply = asyncio.get_running_loop().create_future()
                self._waiting = (opcode, self._serial, reply)

                try:
                    await self._transport.write(rcsp.encode_command(opcode, self._serial, params))

                    async with asyncio.timeout(_REPLY_TIMEOUT):
                        return await reply
                except TimeoutError:
                    if self._transport.closed.is_set():
                        break
                finally:
                    self._waiting = None

        if self._transport.closed.is_set():
            raise LinkError("the connection ended")

        raise SilentError(f"no answer to {opcode:02x} {params.hex()}")

    def _on_bytes(self, data: bytes) -> None:
        for frame in self._decoder.feed(data):
            if frame.is_command:
                self._on_command(frame)
            elif self._waiting and frame.payload[1:2]:
                opcode, serial, reply = self._waiting

                if (frame.opcode, frame.payload[1]) == (
                    opcode,
                    serial,
                ) and not reply.done():
                    reply.set_result(frame.payload[2:])

    def _on_command(self, frame: rcsp.Frame) -> None:
        if frame.opcode == _CUSTOM:
            self._take_custom(frame.payload[1:])

        if frame.wants_reply and frame.payload:
            self._commands.put_nowait(frame)

    async def _attend(self) -> None:
        """Answer the commands of the headphones, which they repeat until then."""
        while True:
            frame = await self._commands.get()

            try:
                await self._transport.write(rcsp.encode_reply(frame.opcode, frame.payload[0]))

                if frame.opcode == _REREAD and frame.payload[1:2] == b"\x00":
                    await self._read_native()
            except HeadsetError as error:
                logger.info("could not attend to %02x: %s", frame.opcode, error)

    def _take_native(self, kind: int, value: bytes) -> None:
        match kind:
            case 0 if value:
                self.state["battery"] = {"main": battery_level(value[0])}
            case 2:
                self.state["keys"] = _decode_keys(value)
            case 5 if value:
                self.state["game"] = value[0] == 2
            case 12 if value:
                self.state["balance"] = value[0]

    def _take_custom(self, data: bytes) -> None:
        for item, value in items.decode(data):
            if value:
                self._take_item(item, value)

        self._on_change()

    def _take_item(self, item: int, value: bytes) -> None:
        match item:
            case items.NOISE if len(value) >= 3:
                self.state["noise"] = _decode_noise(value)
            case items.EQUALIZER if curve := QcyH3Pro.decode(value):
                self.state["equalizer"] = {
                    "preset": curve.preset,
                    "gains": list(curve.gains),
                }
            case items.LDAC:
                self.state["ldac"] = value[0] == 1
            case items.TWO_DEVICES:
                self.state["two_devices"] = value[0] == 1
            case items.SPATIAL:
                self.state["spatial"] = value[0] == 1
            case items.PROMPT_VOLUME:
                self.state["prompt_volume"] = value[0]
            case items.IDLE_POWER_OFF if len(value) >= 2:
                self.state["idle_power_off"] = _minutes(value)
            case items.POWER_OFF_TIMER if len(value) >= 4:
                self.state["timer"] = {
                    "minutes": _minutes(value),
                    "left": _minutes(value[2:]),
                }
            case items.LANGUAGE:
                for language, code in _LANGUAGES.items():
                    if value == code:
                        self.state["language"] = language


def _typed(data: bytes) -> Iterator[tuple[int, bytes]]:
    """Yield the records of the native commands: a length, a type and a value."""
    at = 0

    while at + 2 <= len(data) and (size := data[at]):
        yield data[at + 1], data[at + 2 : at + 1 + size]
        at += 1 + size


def _minutes(value: bytes) -> int:
    minutes = int.from_bytes(value[:2], "little")
    return 0 if minutes == _NEVER else minutes


def _decode_noise(value: bytes) -> State:
    mode, scene, level = value[:3]

    if mode != 1:
        return {"mode": "transparency" if mode == 3 else "off"}

    names = {code: name for name, code in _SCENES.items()}
    return {"mode": "anc", "scene": names.get(scene, "noise"), "level": level}


def _decode_keys(value: bytes) -> dict[str, str]:
    slots = {slot: name for name, slot in _KEY_SLOTS.items()}
    functions = {code: name for name, code in _FUNCTIONS.items()} | {0: "none"}
    keys = {}

    for at in range(0, len(value) - 2, 3):
        key, action, function = value[at : at + 3]

        if (key, action) in slots and function in functions:
            keys[slots[key, action]] = functions[function]

    return keys
