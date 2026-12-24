"""Command line of the daemon of the headphones plugin.

`run` prints a line of JSON for every change, and takes commands on a socket.
`send` hands one command to it and prints the answer.
"""

import json
import logging
import os
import socket
import sys
from pathlib import Path
from typing import Final

_SOCKET: Final = "noctalia-headphones.sock"
_SEND_TIMEOUT: Final = 35.0


def _socket_path() -> Path:
    runtime = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    return Path(runtime) / _SOCKET


def send(command: str) -> int:
    """Hand a command to the daemon, print its answer and return the exit code."""
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(_SEND_TIMEOUT)

        try:
            client.connect(str(_socket_path()))
            client.sendall(command.encode() + b"\n")
            answer = client.makefile().readline()
        except OSError as error:
            answer = json.dumps({"ok": False, "error": str(error)})

    print(answer.strip())
    return 0 if answer and json.loads(answer).get("ok") else 1


def run() -> int:
    """Run the daemon until Noctalia ends it."""
    # Imported here because `send` starts for every click and needs none of it.
    import asyncio

    from gi.events import GLibEventLoopPolicy

    from server import run_alone

    logging.basicConfig(
        level=os.environ.get("HEADPHONES_LOG", "WARNING"),
        format="%(name)s: %(message)s",
    )

    # GLib's own loop, so signals of D-Bus arrive while asyncio waits.
    with asyncio.Runner(loop_factory=GLibEventLoopPolicy().new_event_loop) as runner:
        return runner.run(run_alone(_socket_path()))


def main(arguments: list[str]) -> int:
    """Run the command line."""
    match arguments:
        case ["run"]:
            return run()
        case ["send", command]:
            return send(command)
        case _:
            print("usage: main.py run | send COMMAND", file=sys.stderr)
            return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
