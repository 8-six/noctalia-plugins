"""The daemon: follows the paired headphones, prints them, and obeys commands."""

import asyncio
import contextlib
import fcntl
import json
import logging
import os
import select
import signal
import sys
from pathlib import Path
from typing import Any, Final

from gi.repository import Gio

from bluez import BATTERY, DEVICE, BlueZ
from errors import HeadsetError
from keeper import Keeper, find_model

COMMAND_TIMEOUT: Final = 30.0

_LOCK_TIMEOUT: Final = 5.0
_LONGEST_COMMAND: Final = 4096
_READER_CHECK: Final = 5.0

logger = logging.getLogger(__name__)


class Daemon:
    """All known headphones that are paired, and who asks about them."""

    def __init__(self, path: Path) -> None:
        self._path = path
        self._keepers: dict[str, Keeper] = {}
        self._running: dict[str, asyncio.Task[None]] = {}
        self._changed = asyncio.Event()
        self._stopping = asyncio.Event()

    async def run(self) -> None:
        """Serve until a signal, or until nobody reads the output."""
        loop = asyncio.get_running_loop()

        for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            loop.add_signal_handler(number, self._stopping.set)

        self._bluez = BlueZ(await Gio.bus_get(Gio.BusType.SYSTEM))
        self._bluez.listen(self._on_bluez)
        await self._bluez.start()

        path = self._path
        path.unlink(missing_ok=True)
        previous = os.umask(0o177)

        try:
            server = await asyncio.start_unix_server(self._serve, path, limit=_LONGEST_COMMAND)
        finally:
            os.umask(previous)

        printing = asyncio.create_task(self._print_changes())
        watching = asyncio.create_task(self._watch_reader())
        self._changed.set()

        try:
            await self._stopping.wait()
        finally:
            server.close()
            path.unlink(missing_ok=True)
            tasks = (printing, watching, *self._running.values())

            for task in tasks:
                task.cancel()

            await asyncio.gather(*tasks, return_exceptions=True)

    def _on_bluez(self, path: str, interface: str, _: dict[str, Any]) -> None:
        if interface not in (DEVICE, BATTERY):
            return

        device = self._bluez.get(path, DEVICE)

        if path in self._keepers:
            if device.get("Paired"):
                self._keepers[path].notice()
            else:
                del self._keepers[path]
                self._running.pop(path).cancel()

            self._changed.set()
        elif device.get("Paired"):
            self._keep(path, device.get("Name", ""))

    def _keep(self, path: str, name: str) -> None:
        if model := find_model(name):
            keeper = Keeper(self._bluez, path, model, self._changed.set)
            task = asyncio.create_task(keeper.run())
            task.add_done_callback(self._on_end)
            self._keepers[path] = keeper
            self._running[path] = task

    def _on_end(self, task: asyncio.Task[None]) -> None:
        if not task.cancelled() and (error := task.exception()):
            logger.error("a keeper broke", exc_info=error)
            # The plugin starts the daemon again, which beats one that does nothing.
            self._stopping.set()

    async def _print_changes(self) -> None:
        last = ""

        while True:
            await self._changed.wait()
            self._changed.clear()
            keepers = sorted(self._keepers.items())
            line = json.dumps({"headphones": [keeper.describe() for _, keeper in keepers]})

            if line != last:
                try:
                    print(line, flush=True)
                except BrokenPipeError:
                    self._stopping.set()
                    return

                last = line

    async def _watch_reader(self) -> None:
        """Stop when Noctalia is gone, which nothing else would say while idle."""
        output = select.poll()
        output.register(sys.stdout.fileno(), 0)

        while not output.poll(0):
            await asyncio.sleep(_READER_CHECK)

        self._stopping.set()

    async def _serve(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        try:
            async with asyncio.timeout(COMMAND_TIMEOUT):
                await self._obey(json.loads(await reader.readline()))
            answer: dict[str, Any] = {"ok": True}
        except (HeadsetError, TimeoutError, TypeError, ValueError) as error:
            answer = {"ok": False, "error": str(error) or "timeout"}

        with contextlib.suppress(OSError):
            writer.write(json.dumps(answer).encode() + b"\n")
            await writer.drain()

        writer.close()

    async def _obey(self, command: Any) -> None:
        if not isinstance(command, dict):
            raise TypeError("a command is an object")

        for keeper in self._keepers.values():
            if keeper.describe()["address"] == command.get("address"):
                break
        else:
            raise ValueError("no such headphones")

        match command:
            case {"do": "release"}:
                keeper.release()
            case {"do": "take"}:
                keeper.take()
            case {"do": "set", "key": str(key), "value": value}:
                await keeper.apply(key, value)
            case _:
                raise ValueError("unknown command")


async def run_alone(path: Path) -> int:
    """Run once the daemon of an earlier plugin load has ended."""
    with path.with_suffix(".lock").open("w") as lock:
        try:
            async with asyncio.timeout(_LOCK_TIMEOUT):
                while True:
                    try:
                        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                        break
                    except BlockingIOError:
                        await asyncio.sleep(0.1)
        except TimeoutError:
            logger.error("another daemon is running")
            return 1

        await Daemon(path).run()

    return 0
