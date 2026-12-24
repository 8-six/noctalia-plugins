#!/usr/bin/env python3
"""Checks each plugin's translations: every language has the same keys and placeholders as English,
and every key the code or manifest names exists. Keys nobody names are reported too."""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLURALS = {"zero", "one", "two", "few", "many", "other"}
LITERAL = re.compile(r'"([a-z0-9_]+(?:\.[a-z0-9_]+)+)"')
PATTERN = re.compile(r"`([a-z0-9_]+(?:\.[a-z0-9_]+)*\.)\{")
PREFIX = re.compile(r'"([a-z0-9_]+(?:\.[a-z0-9_]+)*\.)" \.\.')
CALL = re.compile(r'\btrp?\(\s*"([^"]+)"')


def flatten(node: dict, prefix: str = "") -> dict[str, str]:
    flat = {}
    for key, value in node.items():
        if isinstance(value, dict) and not set(value) <= PLURALS:
            flat |= flatten(value, f"{prefix}{key}.")
        else:
            flat[prefix + key] = value["other"] if isinstance(value, dict) else value
    return flat


def placeholders(text: str) -> set[str]:
    return set(re.findall(r"\{(\w+)\}", text))


def check(plugin: Path) -> list[str]:
    languages = {p.stem: flatten(json.loads(p.read_text("utf-8"))) for p in (plugin / "translations").glob("*.json")}
    english = languages.pop("en", None)
    if english is None:
        return ["translations/en.json is missing"]
    problems = []
    for name, texts in sorted(languages.items()):
        problems += [f"{name}: missing {key}" for key in sorted(english.keys() - texts.keys())]
        problems += [f"{name}: unknown {key}" for key in sorted(texts.keys() - english.keys())]
        problems += [
            f"{name}: {key} has other placeholders than en"
            for key in sorted(english.keys() & texts.keys())
            if placeholders(english[key]) != placeholders(texts[key])
        ]
    files = [p for p in plugin.rglob("*.luau") if "tests" not in p.parts] + [plugin / "plugin.toml"]
    source = "\n".join(p.read_text("utf-8") for p in files)
    problems += [
        f"code asks for {key}, which no translation has" for key in sorted(set(CALL.findall(source)) - english.keys())
    ]
    prefixes = tuple(set(PATTERN.findall(source)) | set(PREFIX.findall(source)))
    named = set(LITERAL.findall(source)) | {key for key in english if f'"{key}"' in source}
    # A group named on its own ("auth") is joined with a value at run time.
    named |= {key for key in english if "." in key and f'"{key.rsplit(".", 1)[0]}",' in source}
    problems += [f"en: nothing uses {key}" for key in sorted(english.keys() - named) if not key.startswith(prefixes)]
    return problems


def main() -> int:
    failed = False
    for manifest in sorted(ROOT.glob("*/plugin.toml")):
        for problem in check(manifest.parent):
            failed = True
            print(f"{manifest.parent.name}: {problem}")
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
