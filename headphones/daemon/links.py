"""The two ways to reach the controls: a serial port, or a GATT service."""

import asyncio
import contextlib
import logging
import socket
from collections.abc import Callable
from typing import Final

from gi.repository import GLib

from bluez import (
    ADAPTER,
    CHARACTERISTIC,
    CONNECT_TIMEOUT,
    DEVICE,
    SERVICE,
    BlueZ,
    service_uuid,
)
from errors import LinkError

SCAN_TIMEOUT: Final = 20.0

_CONNECT_TRIES: Final = 3
_SERIAL_TIMEOUT: Final = 8.0
_PIECE_PAUSE: Final = 0.06  # pieces without a pause crashed a QCY H3 Pro
_READ_SIZE: Final = 1024
# Two places of an advertisement hold the address of the audio side, each in this
# odd order. Earbuds use the second for the other bud.
_ADDRESS_ORDERS: Final = ((12, 11, 13, 16, 15, 14), (19, 18, 20, 23, 22, 21))

logger = logging.getLogger(__name__)


class SerialLink:
    """Bytes over RFCOMM, on the connection that already carries the audio."""

    def __init__(self, port: socket.socket) -> None:
        self.closed = asyncio.Event()
        self._port = port
        self._reading: asyncio.Task[None] | None = None

    @classmethod
    async def open(cls, address: str, channel: int) -> SerialLink:
        """Connect to a channel of a paired device.

        Raises:
            LinkError: If the device does not take the connection.
        """
        try:
            port = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_STREAM, socket.BTPROTO_RFCOMM)
        except OSError as error:
            raise LinkError(f"no serial ports over Bluetooth: {error}") from error

        port.setblocking(False)

        try:
            async with asyncio.timeout(_SERIAL_TIMEOUT):
                await asyncio.get_running_loop().sock_connect(port, (address, channel))
        except (OSError, TimeoutError) as error:
            port.close()
            raise LinkError(f"serial channel {channel}: {error!r}") from error

        return cls(port)

    async def start(self, on_bytes: Callable[[bytes], None]) -> None:
        """Hand every received piece to `on_bytes`."""
        self._reading = asyncio.create_task(self._read(on_bytes))

    async def _read(self, on_bytes: Callable[[bytes], None]) -> None:
        loop = asyncio.get_running_loop()

        try:
            while data := await loop.sock_recv(self._port, _READ_SIZE):
                on_bytes(data)
        except OSError as error:
            logger.info("serial link lost: %s", error)
        finally:
            self.closed.set()

    async def write(self, data: bytes) -> None:
        """Send a frame."""
        try:
            await asyncio.get_running_loop().sock_sendall(self._port, data)
        except OSError as error:
            raise LinkError(f"serial write: {error}") from error

    async def close(self) -> None:
        """End the connection. The audio goes on."""
        if self._reading:
            self._reading.cancel()

            with contextlib.suppress(asyncio.CancelledError):
                await self._reading

        self._port.close()
        self.closed.set()


class GattLink:
    """The characteristics of one GATT service, by their 16-bit UUID."""

    def __init__(self, bluez: BlueZ, device: str, service: int, *, is_own: bool) -> None:
        self.closed = asyncio.Event()
        self._bluez = bluez
        self._device = device
        self._is_own = is_own
        self._paths = self._find_characteristics(service)
        self._handlers: dict[str, Callable[[bytes], None]] = {}
        self._stop_listening = bluez.listen(self._on_change)

    @classmethod
    async def open(
        cls,
        bluez: BlueZ,
        audio: str,
        service: int,
        company: int,
        names: tuple[str, ...],
    ) -> GattLink:
        """Connect to the service of the headphones whose audio side is `audio`.

        Raises:
            LinkError: If they are not found, or do not have the service.
        """
        if service_uuid(service) in bluez.get(audio, DEVICE).get("UUIDs", ()) and (
            _find_service(bluez, audio, service)
        ):
            return cls(bluez, audio, service, is_own=False)

        device = await _find_advertiser(bluez, audio, company, names)
        was_connected = bluez.get(device, DEVICE).get("Connected", False)

        try:
            await _connect(bluez, device)
            has_services = await bluez.wait_for(
                lambda: bluez.get(device, DEVICE).get("ServicesResolved", False),
                CONNECT_TIMEOUT,
            )

            if not has_services or not _find_service(bluez, device, service):
                raise LinkError(f"no service {service:04x}")
        except LinkError, asyncio.CancelledError:
            if not was_connected:
                await _disconnect(bluez, device)
            raise

        return cls(bluez, device, service, is_own=not was_connected)

    def has(self, short: int) -> bool:
        """Whether the service has this characteristic."""
        return short in self._paths

    def write_size(self, short: int) -> int:
        """Return how many bytes fit in one write."""
        mtu = self._bluez.get(self._path(short), CHARACTERISTIC).get("MTU", 23)
        return max(mtu, 23) - 3

    async def read(self, short: int) -> bytes:
        """Read a characteristic."""
        value = await self._bluez.call(
            self._path(short),
            CHARACTERISTIC,
            "ReadValue",
            GLib.Variant("(a{sv})", ({},)),
        )
        return bytes(value)

    async def write(self, short: int, data: bytes) -> None:
        """Write a characteristic, without a response when it allows that."""
        path = self._path(short)
        flags = self._bluez.get(path, CHARACTERISTIC).get("Flags", ())
        kind = "command" if "write-without-response" in flags else "request"
        await self._bluez.call(
            path,
            CHARACTERISTIC,
            "WriteValue",
            GLib.Variant("(aya{sv})", (data, {"type": GLib.Variant("s", kind)})),
        )

    async def notify(self, short: int, handler: Callable[[bytes], None]) -> None:
        """Hand every value the headphones announce to `handler`."""
        path = self._path(short)
        self._handlers[path] = handler
        await self._bluez.call(path, CHARACTERISTIC, "StartNotify")

    async def close(self) -> None:
        """End the connection, unless something else made it."""
        self._stop_listening()
        self.closed.set()

        if self._is_own:
            await _disconnect(self._bluez, self._device)
            return

        for path in self._handlers:
            with contextlib.suppress(LinkError):
                await self._bluez.call(path, CHARACTERISTIC, "StopNotify")

    def _path(self, short: int) -> str:
        try:
            return self._paths[short]
        except KeyError as error:
            raise LinkError(f"no characteristic {short:04x}") from error

    def _find_characteristics(self, service: int) -> dict[int, str]:
        parent = _find_service(self._bluez, self._device, service)
        return {
            int(properties["UUID"][:8], 16): path
            for path, interfaces in self._bluez.objects.items()
            if (properties := interfaces.get(CHARACTERISTIC)) and properties.get("Service") == parent
        }

    def _on_change(self, path: str, interface: str, changes: dict[str, object]) -> None:
        if path == self._device and interface == DEVICE:
            if not self._bluez.get(path, DEVICE).get("Connected", False):
                self.closed.set()
        elif interface == CHARACTERISTIC and path in self._handlers and "Value" in changes:
            self._handlers[path](bytes(changes["Value"]))


class GattSerial:
    """A characteristic to write and one that announces, used as a serial port."""

    def __init__(self, gatt: GattLink, write: int, notify: int) -> None:
        self.closed = gatt.closed
        self._gatt = gatt
        self._write = write
        self._notify = notify

    async def start(self, on_bytes: Callable[[bytes], None]) -> None:
        """Hand every received piece to `on_bytes`."""
        await self._gatt.notify(self._notify, on_bytes)

    async def write(self, data: bytes) -> None:
        """Send a frame, in pieces when it does not fit in one packet."""
        for at in range(0, len(data), size := self._gatt.write_size(self._write)):
            if at:
                await asyncio.sleep(_PIECE_PAUSE)

            await self._gatt.write(self._write, data[at : at + size])

    async def close(self) -> None:
        """End the connection."""
        await self._gatt.close()


def advertised_addresses(data: bytes) -> set[str]:
    """Return the addresses of the audio side that an advertisement names."""
    return {":".join(f"{data[i]:02X}" for i in order) for order in _ADDRESS_ORDERS if len(data) > max(order)}


def _find_service(bluez: BlueZ, device: str, service: int) -> str | None:
    uuid = service_uuid(service)

    for path, interfaces in bluez.objects.items():
        properties = interfaces.get(SERVICE)

        if properties and properties["Device"] == device and properties["UUID"] == uuid:
            return path

    return None


async def _find_advertiser(bluez: BlueZ, audio: str, company: int, names: tuple[str, ...]) -> str:
    """Scan for the control side of headphones, which has an address of its own."""
    address = bluez.get(audio, DEVICE)["Address"]
    adapter = bluez.get(audio, DEVICE)["Adapter"]

    def advertisers() -> dict[str, bytes]:
        # Without a signal strength the entry is a memory of an earlier scan.
        return {
            path: bytes(data[company])
            for path, interfaces in bluez.objects.items()
            if (device := interfaces.get(DEVICE))
            and ("RSSI" in device or device.get("Connected"))
            and company in (data := device.get("ManufacturerData", {}))
        }

    def named() -> list[str]:
        return [p for p, d in advertisers().items() if address in advertised_addresses(d)]

    scan_filter = GLib.Variant("(a{sv})", ({"Transport": GLib.Variant("s", "le")},))
    await bluez.call(adapter, ADAPTER, "SetDiscoveryFilter", scan_filter)
    await bluez.call(adapter, ADAPTER, "StartDiscovery")

    try:
        if await bluez.wait_for(lambda: bool(named()), SCAN_TIMEOUT):
            return named()[0]

        # Firmware that names no address. One pair of this model near is ours.
        near = [path for path in advertisers() if bluez.get(path, DEVICE).get("Name", "").startswith(names)]

        if len(near) == 1:
            return near[0]
    finally:
        with contextlib.suppress(LinkError):
            await bluez.call(adapter, ADAPTER, "StopDiscovery")

    raise LinkError("not found in the scan; another app may be connected to them")


async def _connect(bluez: BlueZ, device: str) -> None:
    for attempt in range(1, _CONNECT_TRIES + 1):
        try:
            await bluez.call(device, DEVICE, "Connect", seconds=CONNECT_TIMEOUT)
        except LinkError as error:
            if attempt == _CONNECT_TRIES:
                raise

            logger.info("connecting again: %s", error)
            await asyncio.sleep(attempt)
        else:
            return


async def _disconnect(bluez: BlueZ, device: str) -> None:
    with contextlib.suppress(LinkError):
        await bluez.call(device, DEVICE, "Disconnect")
