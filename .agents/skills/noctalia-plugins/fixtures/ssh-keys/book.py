#!/usr/bin/env python3
"""Writes the accounts, and uses of the last two days, into the folder of the plugin."""

import hashlib
import json
import struct
import sys
import time
import zlib
from pathlib import Path

NAMES = ["GitHub personal", "Acme auth", "Acme signing", "Norte auth", "Norte signing", "Old laptop"]


def blob(position: int) -> str:
    return "AAAAC3NzaC1lZDI1NTE5AAAAI" + "ABCDEF"[position] * 43


def account(name: str, mail: str, key: int, signs: str, places: list[tuple[str, str]]) -> dict:
    return {
        "id": name.lower(),
        "name": name,
        "author": "Ana Souza",
        "mail": mail,
        "key": blob(key),
        "signs": signs,
        "places": [{"host": host, "path": path} for host, path in places],
    }


def chunk(kind: bytes, body: bytes) -> bytes:
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))


def picture(name: str, size: int = 128) -> bytes:
    """A PNG with blocks that mirror, like the ones GitHub makes for who has no photo."""
    seed = hashlib.sha256(name.encode()).digest()
    ink, paper = bytes(90 + value % 140 for value in seed[:3]), bytes([236, 236, 240])
    cells = [(x - 14) // 20 for x in range(size)]
    rows = b""

    for line in cells:
        row = [0 <= line < 5 and 0 <= c < 5 and seed[3 + line * 3 + min(c, 4 - c)] % 2 for c in cells]
        rows += b"\0" + b"".join(ink if on else paper for on in row)

    head = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    body = chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")
    return b"\x89PNG\r\n\x1a\n" + body


BOOK = {
    "keys": [{"kind": "ssh-ed25519", "blob": blob(i), "name": name} for i, name in enumerate(NAMES)],
    "accounts": [
        account("Personal", "7+ana-dev@users.noreply.github.com", 0, "same", [("github.com", "ana-dev")]),
        account("Acme", "ana@acme.example", 1, blob(2), [("github.com", "acme"), ("github.com", "acme-labs")]),
        account("Norte", "ana@norte.example", 3, blob(4), [("github.com", "estudio-norte"), ("git.norte.example", "")]),
    ],
}

GITHUB = "https://github.com"
USES = [
    (1700, "account", "norte", "fetch", "git@norte.git.norte.example.noctalia", "'loja/site.git'"),
    (1640, "account", "norte", "commit", f"{GITHUB}/estudio-norte/loja", "loja"),
    (64, "account", "personal", "commit", f"{GITHUB}/ana-dev/dotfiles", "dotfiles"),
    (51, "none", "-", "fetch", "git@github.com", "'outra-org/site'"),
    (40, "account", "acme", "push", "git@acme.github.com.noctalia", "'acme-labs/site.git'"),
    (18, "account", "personal", "test", "git@personal.github.com.noctalia", ""),
    (2, "account", "acme", "commit", f"{GITHUB}/acme/app", "app"),
]

data = Path(sys.argv[1])
now = int(time.time())
KINDS = {"ana-dev": "user", "acme": "organization", "acme-labs": "organization", "estudio-norte": "organization"}
PROFILES = {name: {"kind": kind, "at": now - 60, "picture": ""} for name, kind in KINDS.items()}
data.joinpath("profiles.json").write_text(json.dumps(PROFILES))
data.joinpath("photos").mkdir(exist_ok=True)
data.joinpath("photos", "ana-dev").write_bytes(picture("ana-dev"))
data.joinpath("book.json").write_text(json.dumps(BOOK))
data.joinpath("uses.log").write_text("".join("\t".join([str(now - ago * 60), *rest]) + "\n" for ago, *rest in USES))
