#!/usr/bin/env python3
"""A virtual mouse for headless sway, driven by lines on a FIFO.

Speaks the Wayland wire protocol directly (wlr-virtual-pointer), so the image needs no extra packages.
It stays connected for the whole session: a seat without a pointer device never sends pointer events.

    move X Y [MS]   glide to a position (default 60 ms)
    down|up BUTTON  1 left, 2 middle, 3 right
    scroll STEPS    positive is down
    sleep MS
"""

import os
import socket
import struct
import time

RUNTIME = os.environ["XDG_RUNTIME_DIR"]
FIFO = f"{RUNTIME}/pointer"
WIDTH, HEIGHT = 2560, 1440  # as in sway.conf
BUTTONS = {"1": 0x110, "2": 0x112, "3": 0x111}
REGISTRY, SYNC, MANAGER, POINTER = 2, 3, 4, 5
FRAME_MS = 8


def pack_string(text):
    data = text.encode() + b"\0"
    return struct.pack("<I", len(data)) + data + b"\0" * (-len(data) % 4)


class Pointer:
    def __init__(self):
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.connect(f"{RUNTIME}/{os.environ['WAYLAND_DISPLAY']}")
        self.x, self.y = WIDTH / 2, HEIGHT - 5
        self.send(1, 1, struct.pack("<I", REGISTRY))  # wl_display.get_registry
        self.send(1, 0, struct.pack("<I", SYNC))  # wl_display.sync
        name, version = self.find("zwlr_virtual_pointer_manager_v1")
        self.send(
            REGISTRY,
            0,
            struct.pack("<I", name)
            + pack_string("zwlr_virtual_pointer_manager_v1")
            + struct.pack("<II", version, MANAGER),
        )
        self.send(MANAGER, 0, struct.pack("<II", 0, POINTER))  # create_virtual_pointer
        self.place(self.x, self.y)

    def send(self, target, opcode, payload=b""):
        self.socket.sendall(struct.pack("<II", target, (8 + len(payload)) << 16 | opcode) + payload)

    def find(self, interface):
        buffer, found = b"", None
        while True:
            buffer += self.socket.recv(65536)
            while len(buffer) >= 8:
                target, word = struct.unpack_from("<II", buffer)
                size = word >> 16
                if len(buffer) < size:
                    break
                body, buffer = buffer[8:size], buffer[size:]
                if target == REGISTRY and word & 0xFFFF == 0:
                    name, length = struct.unpack_from("<II", body)
                    if body[8 : 8 + length - 1].decode() == interface:
                        found = name, struct.unpack_from("<I", body, len(body) - 4)[0]
                elif target == SYNC:
                    if found is None:
                        raise SystemExit(f"{interface} is not available")
                    return found

    @staticmethod
    def now():
        return int(time.monotonic() * 1000) & 0xFFFFFFFF

    def frame(self):
        self.send(POINTER, 4)

    def place(self, x, y):
        self.x, self.y = x, y
        self.send(POINTER, 1, struct.pack("<IIIII", self.now(), round(x * 10), round(y * 10), WIDTH * 10, HEIGHT * 10))
        self.frame()

    def move(self, x, y, duration=60):
        x0, y0 = self.x, self.y
        steps = max(1, duration // FRAME_MS)
        for i in range(1, steps + 1):
            t = i / steps
            t = t * t * (3 - 2 * t)
            self.place(x0 + (x - x0) * t, y0 + (y - y0) * t)
            time.sleep(FRAME_MS / 1000)

    def button(self, button, state):
        self.send(POINTER, 2, struct.pack("<III", self.now(), BUTTONS[button], state))
        self.frame()

    def scroll(self, steps):
        for _ in range(abs(steps)):
            sign = 1 if steps > 0 else -1
            self.send(POINTER, 5, struct.pack("<I", 0))  # axis_source: wheel
            self.send(POINTER, 7, struct.pack("<IIii", self.now(), 0, sign * 15 * 256, sign))  # axis_discrete
            self.frame()
            time.sleep(0.03)


def run(pointer, line):
    match line.split():
        case ["move", x, y]:
            pointer.move(float(x), float(y))
        case ["move", x, y, ms]:
            pointer.move(float(x), float(y), int(ms))
        case ["down", button]:
            pointer.button(button, 1)
        case ["up", button]:
            pointer.button(button, 0)
        case ["scroll", steps]:
            pointer.scroll(int(steps))
        case ["sleep", ms]:
            time.sleep(int(ms) / 1000)
        case ["ack", path]:
            open(path, "w").close()


def main():
    pointer = Pointer()
    os.mkfifo(FIFO)
    while True:
        with open(FIFO) as commands:
            for line in commands:
                run(pointer, line)


main()
