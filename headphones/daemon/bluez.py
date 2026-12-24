"""BlueZ over the system bus: its objects, kept up to date, and calls to them."""

import asyncio
from collections.abc import Callable, Mapping
from typing import Any, Final

from gi.repository import Gio, GLib

from errors import LinkError

ADAPTER: Final = "org.bluez.Adapter1"
BATTERY: Final = "org.bluez.Battery1"
CHARACTERISTIC: Final = "org.bluez.GattCharacteristic1"
DEVICE: Final = "org.bluez.Device1"
SERVICE: Final = "org.bluez.GattService1"

CALL_TIMEOUT: Final = 10.0
CONNECT_TIMEOUT: Final = 30.0

_NAME: Final = "org.bluez"
_OBJECTS: Final = "org.freedesktop.DBus.ObjectManager"
_PROPERTIES: Final = "org.freedesktop.DBus.Properties"

type Properties = dict[str, Any]
type Listener = Callable[[str, str, Properties], None]


def service_uuid(short: int) -> str:
    """Return the full form of a 16-bit UUID."""
    return f"{short:08x}-0000-1000-8000-00805f9b34fb"


def _plain(properties: Mapping[str, Any]) -> Properties:
    return {name: value.unpack() if isinstance(value, GLib.Variant) else value for name, value in properties.items()}


class BlueZ:
    """The objects of BlueZ, by path and interface.

    Attributes:
        objects: Properties of every interface of every object.
    """

    def __init__(self, bus: Gio.DBusConnection) -> None:
        self.objects: dict[str, dict[str, Properties]] = {}
        self._bus = bus
        self._listeners: list[Listener] = []
        self._changed = asyncio.Event()

    async def start(self) -> None:
        """Read what BlueZ has now, and follow it from here on."""
        for interface, signal, handler in (
            (_OBJECTS, "InterfacesAdded", self._on_added),
            (_OBJECTS, "InterfacesRemoved", self._on_removed),
            (_PROPERTIES, "PropertiesChanged", self._on_properties),
        ):
            self._bus.signal_subscribe(_NAME, interface, signal, None, None, Gio.DBusSignalFlags.NONE, handler)

        self._bus.signal_subscribe(
            "org.freedesktop.DBus",
            "org.freedesktop.DBus",
            "NameOwnerChanged",
            None,
            _NAME,
            Gio.DBusSignalFlags.NONE,
            self._on_owner,
        )
        await self._read_all()

    def listen(self, listener: Listener) -> Callable[[], None]:
        """Call `listener` with path, interface and changes; returns the way to stop."""
        self._listeners.append(listener)
        return lambda: self._listeners.remove(listener)

    def get(self, path: str, interface: str) -> Properties:
        """Return the properties of an interface, empty when it is not there."""
        return self.objects.get(path, {}).get(interface, {})

    async def wait_for(self, is_met: Callable[[], bool], seconds: float) -> bool:
        """Wait until the objects meet a condition, and return whether they did."""
        try:
            async with asyncio.timeout(seconds):
                while not is_met():
                    self._changed.clear()
                    await self._changed.wait()
        except TimeoutError:
            return False

        return True

    async def call(
        self,
        path: str,
        interface: str,
        method: str,
        arguments: GLib.Variant | None = None,
        seconds: float = CALL_TIMEOUT,
    ) -> Any:
        """Call a method and return its first result.

        Raises:
            LinkError: If BlueZ answers with an error, or not at all.
        """
        try:
            result = await self._bus.call(
                _NAME,
                path,
                interface,
                method,
                arguments,
                None,
                Gio.DBusCallFlags.NONE,
                round(seconds * 1000),
            )
        except GLib.Error as error:
            raise LinkError(f"{interface}.{method}: {error.message}") from error

        values = result.unpack()
        return values[0] if values else None

    async def _read_all(self) -> None:
        try:
            objects = await self.call("/", _OBJECTS, "GetManagedObjects")
        except LinkError:
            # BlueZ is not running. Its owner changing brings us back here.
            return

        for path, interfaces in objects.items():
            for interface, properties in interfaces.items():
                self._merge(path, interface, properties)

    def _merge(self, path: str, interface: str, properties: Mapping[str, Any]) -> None:
        plain = _plain(properties)
        self.objects.setdefault(path, {}).setdefault(interface, {}).update(plain)
        self._tell(path, interface, plain)

    def _tell(self, path: str, interface: str, changes: Properties) -> None:
        self._changed.set()

        for listener in tuple(self._listeners):
            listener(path, interface, changes)

    def _on_added(self, *event: Any) -> None:
        path, interfaces = event[5].unpack()

        for interface, properties in interfaces.items():
            self._merge(path, interface, properties)

    def _on_removed(self, *event: Any) -> None:
        path, interfaces = event[5].unpack()
        known = self.objects.get(path, {})

        for interface in interfaces:
            known.pop(interface, None)

        if not known:
            self.objects.pop(path, None)

        for interface in interfaces:
            self._tell(path, interface, {})

    def _on_properties(self, *event: Any) -> None:
        interface, changes, dropped = event[5].unpack()
        path = event[2]
        known = self.objects.get(path, {}).get(interface, {})

        for name in dropped:
            known.pop(name, None)

        self._merge(path, interface, changes)

    def _on_owner(self, *event: Any) -> None:
        _, _, owner = event[5].unpack()
        gone = list(self.objects)
        self.objects.clear()

        for path in gone:
            self._tell(path, DEVICE, {})

        if owner:
            self._reading = asyncio.ensure_future(self._read_all())
