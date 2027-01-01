#!/usr/bin/env python3
"""Writes the accounts, and uses of the last two days, into the folder of the plugin."""

import json
import sys
import time
from pathlib import Path

NAMES = ["GitHub personal", "Acme auth", "Acme signing", "Norte auth", "Norte signing", "Lab"]


def blob(position: int) -> str:
    return "AAAAC3NzaC1lZDI1NTE5AAAAI" + "ABCDEF"[position] * 43


def account(name: str, host_mail: str, key: int, signs: str, places: list[tuple[str, str]]) -> dict:
    return {
        "id": name.lower(),
        "name": name,
        "author": "Ana Souza",
        "mail": f"ana@{host_mail}",
        "key": blob(key),
        "signs": signs,
        "places": [{"host": host, "path": path} for host, path in places],
    }


def server(name: str, hosts: list[str], key: int) -> dict:
    return {"id": name, "hosts": hosts, "user": "deploy", "key": blob(key)}


BOOK = {
    "keys": [{"kind": "ssh-ed25519", "blob": blob(i), "name": name} for i, name in enumerate(NAMES)],
    "accounts": [
        account("Personal", "example.com", 0, "same", [("github.com", "ana-dev")]),
        account("Acme", "acme.example", 1, blob(2), [("github.com", "acme"), ("github.com", "acme-labs")]),
        account("Norte", "norte.example", 3, blob(4), [("github.com", "estudio-norte"), ("git.norte.example", "")]),
    ],
    "servers": [server("lab", ["*.lab.example", "10.0.*"], 5), server("web", ["web1.lab.example"], 5)],
}

GITHUB = "https://github.com"
USES = [
    (1700, "account", "norte", "fetch", "git@norte.git.norte.example.noctalia", "'loja/site.git'"),
    (1640, "account", "norte", "commit", f"{GITHUB}/estudio-norte/loja", "loja"),
    (64, "account", "personal", "commit", f"{GITHUB}/ana-dev/dotfiles", "dotfiles"),
    (51, "none", "-", "fetch", "git@github.com", "'outra-org/site'"),
    (40, "account", "acme", "push", "git@acme.github.com.noctalia", "'acme-labs/site.git'"),
    (18, "server", "web", "connect", "web1.lab.example", ""),
    (2, "account", "acme", "commit", f"{GITHUB}/acme/app", "app"),
]

data = Path(sys.argv[1])
now = int(time.time())
data.joinpath("book.json").write_text(json.dumps(BOOK))
data.joinpath("uses.log").write_text("".join("\t".join([str(now - ago * 60), *rest]) + "\n" for ago, *rest in USES))
