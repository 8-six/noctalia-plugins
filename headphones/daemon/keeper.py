"""Keeps the controls of one pair of headphones connected while it plays here."""

import asyncio
import contextlib
import logging
from collections.abc import Callable
from typing import Any, Final

from bluez import BATTERY, DEVICE, BlueZ
from capsule import NAME as CAPSULE_NAME
from capsule import Capsule
from errors import HeadsetError, LinkError, RefusedError, WrongModelError
from h3pro import NAME as H3_PRO_NAME
from h3pro import H3Pro
from headset import Headset, State

MODELS: Final[dict[str, type[H3Pro] | type[Capsule]]] = {
    H3_PRO_NAME.casefold(): H3Pro,
    CAPSULE_NAME.casefold(): Capsule,
}

_SETTLE: Final = 1.5  # the audio profiles connect first
_REFRESH: Final = 120.0
_RESTART: Final = 45.0
_WAITS: Final = (2, 5, 10, 30, 60)

logger = logging.getLogger(__name__)


def find_model(name: str) -> type[H3Pro] | type[Capsule] | None:
    """Return the model with exactly this name, since similar names are others."""
    return MODELS.get(" ".join(name.split()).casefold())


class Keeper:
    """One paired pair of headphones, and the session with its controls.

    Attributes:
        status: `away`, `connecting`, `ready`, `restarting`, `released`, `failed` or
            `unsupported`.
    """

    def __init__(
        self,
        bluez: BlueZ,
        path: str,
        model: type[H3Pro] | type[Capsule],
        on_change: Callable[[], None],
    ) -> None:
        self.status = "away"
        self._bluez = bluez
        self._path = path
        self._model = model
        self._on_change = on_change
        self._session: Headset | None = None
        self._error: str | None = None
        self._is_released = False
        self._restart_ends = 0.0
        self._wake = asyncio.Event()
        self._applying = asyncio.Lock()

    @property
    def is_here(self) -> bool:
        """Whether the headphones are connected to this computer."""
        return bool(self._bluez.get(self._path, DEVICE).get("Connected"))

    def describe(self) -> State:
        """Return what the panel shows of these headphones."""
        device = self._bluez.get(self._path, DEVICE)
        description: State = {
            "address": device.get("Address"),
            "name": device.get("Name"),
            "status": self.status,
            "connected": self.is_here,
            "features": self._model.features,
            "restarts": [],
            "state": {},
        }

        if self._error:
            description["error"] = self._error

        if self._session:
            description["restarts"] = sorted(self._session.restarts)
            description["state"] = self._session.state
        elif self.is_here and (level := self._bluez.get(self._path, BATTERY).get("Percentage")):
            # What the audio side says, coarser, while the controls are not connected.
            battery = {"main": {"level": level, "charging": False}}
            description["state"] = {"battery": battery}

        return description

    def notice(self) -> None:
        """React to a change of the audio side."""
        if not self.is_here:
            self._is_released = False

        self._wake.set()

    def release(self) -> None:
        """Leave the controls to another device until the next connection."""
        self._is_released = True
        self._wake.set()

    def take(self) -> None:
        """Connect the controls again, now."""
        self._is_released = False
        self._error = None
        self._wake.set()

    async def apply(self, key: str, value: Any) -> None:
        """Change a setting.

        Raises:
            HeadsetError: If the controls are not connected, or do not take it.
        """
        async with self._applying:
            if not self._session:
                raise LinkError("the controls are not connected")

            restarts = key in self._session.restarts

            if restarts and self._session.state.get(key) == value:
                return

            if restarts:
                self._restart_ends = asyncio.get_running_loop().time() + _RESTART

            await self._session.apply(key, value)
            self._on_change()

    async def run(self) -> None:
        """Connect whenever the headphones are here, until cancelled."""
        failures = 0

        while True:
            self._wake.clear()

            if not self._wants_session():
                failures = 0
                self._set_status(self._idle_status())
                await self._sleep(self._restart_left() or None)
                continue

            self._set_status("restarting" if self._restart_left() else "connecting")

            try:
                await asyncio.sleep(_SETTLE)
                await self._hold_session()
                failures = 0
            except WrongModelError as error:
                logger.warning("%s is another model: %s", self._path, error)
                self._error = str(error)
                self._set_status("unsupported")
                await self._wait_unwanted()
            except HeadsetError as error:
                logger.warning("attempt %d: %s", failures + 1, error)
                wait = _WAITS[min(failures, len(_WAITS) - 1)]
                failures += 1

                if failures > 1 and not self._restart_left():
                    self._error = str(error)
                    self._set_status("failed")

                await self._sleep(wait)

    def _wants_session(self) -> bool:
        return self.is_here and not self._is_released

    def _idle_status(self) -> str:
        if self.is_here:
            return "released"

        return "restarting" if self._restart_left() else "away"

    def _restart_left(self) -> float:
        return max(0.0, self._restart_ends - asyncio.get_running_loop().time())

    async def _sleep(self, seconds: float | None) -> None:
        with contextlib.suppress(TimeoutError):
            async with asyncio.timeout(seconds):
                await self._wake.wait()

    async def _hold_session(self) -> None:
        opening = asyncio.create_task(self._model.open(self._bluez, self._path, self._on_change))

        if not await self._finish_while_wanted(opening):
            return

        session: Headset = opening.result()

        try:
            loading = asyncio.create_task(session.load())

            if not await self._finish_while_wanted(loading):
                return

            loading.result()
            self._session = session
            self._error = None
            self._restart_ends = 0.0
            self._set_status("ready")
            await self._watch(session)
        finally:
            self._session = None
            await session.close()

    async def _finish_while_wanted(self, task: asyncio.Task[Any]) -> bool:
        """Wait for a task, or cancel it when the session is no longer wanted."""
        waking = asyncio.create_task(self._wait_unwanted())

        try:
            await asyncio.wait((task, waking), return_when=asyncio.FIRST_COMPLETED)
            return task.done()
        finally:
            for unfinished in (task, waking):
                if not unfinished.done():
                    unfinished.cancel()
                    await asyncio.wait((unfinished,))

    async def _wait_unwanted(self) -> None:
        while self._wants_session():
            self._wake.clear()
            await self._wake.wait()

    async def _watch(self, session: Headset) -> None:
        """Stay until the connection ends or is no longer wanted."""
        closing = asyncio.create_task(session.wait_closed())
        unwanted = asyncio.create_task(self._wait_unwanted())

        try:
            while True:
                done, _ = await asyncio.wait(
                    (closing, unwanted),
                    timeout=_REFRESH,
                    return_when=asyncio.FIRST_COMPLETED,
                )

                if done:
                    return

                try:
                    await session.refresh()
                except RefusedError as error:
                    logger.info("refresh: %s", error)
        finally:
            closing.cancel()
            unwanted.cancel()

    def _set_status(self, status: str) -> None:
        if status != self.status:
            logger.info("%s: %s", self._path, status)

        self.status = status
        self._on_change()
