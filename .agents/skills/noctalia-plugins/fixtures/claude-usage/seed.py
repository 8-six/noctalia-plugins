#!/usr/bin/env python3
"""Folders of Claude Code for three people who do not exist: answers, transcripts and open sessions."""

import json
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

NOW = datetime.now(timezone.utc)
HOME = Path.home()
# When the first process began: an open session has the one of its own.
START = Path("/proc/1/stat").read_text().rsplit(") ", 1)[1].split()[19]


def stamp(ago: timedelta) -> str:
    return (NOW - ago).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def window(percent: float, hours: float) -> dict:
    return {"utilization": percent, "resets_at": stamp(-timedelta(hours=hours))}


def answer(plan: str | None, rates: dict | None) -> str:
    inner = {
        "subscription_type": plan,
        "rate_limits_available": plan is not None,
        "rate_limits": rates,
        "behaviors": None,
    }
    reply = {"subtype": "success", "request_id": "usage", "response": inner}
    return json.dumps({"type": "control_response", "response": reply}) + "\n"


def used(number: int, model: str, tokens: int, ago: timedelta) -> str:
    usage = {
        "input_tokens": tokens // 10,
        "cache_creation_input_tokens": tokens * 7 // 10,
        "cache_read_input_tokens": tokens * 9,
        "output_tokens": tokens // 5,
        "cache_creation": {"ephemeral_1h_input_tokens": tokens * 7 // 10, "ephemeral_5m_input_tokens": 0},
        "speed": "standard",
    }
    message = {"model": model, "id": f"msg_{number}", "role": "assistant", "content": [], "usage": usage}
    line = {"message": message, "type": "assistant", "uuid": f"u{number}", "timestamp": stamp(ago)}
    return json.dumps(line, separators=(",", ":")) + "\n"


def edited(added: int, removed: int) -> str:
    patch = [{"oldStart": 1, "lines": ["+x"] * added + ["-y"] * removed}]
    result = {"type": "update", "filePath": "/x", "originalFile": '["+"]', "structuredPatch": patch}
    line = {"type": "user", "toolUseResult": result, "uuid": "e1", "timestamp": stamp(timedelta())}
    return json.dumps(line, separators=(",", ":")) + "\n"


def account(
    name: str, login: dict, reply: str, models: list, week: list, lines: tuple, sessions: list, ago: int
) -> None:
    folder = HOME / name
    (folder / "projects/-home-ana-shop").mkdir(parents=True)
    (folder / "sessions").mkdir()
    (folder / "answer.json").write_text(reply)
    config = HOME / ".claude.json" if name == ".claude" else folder / ".claude.json"
    config.write_text(json.dumps({"numStartups": 3, "oauthAccount": login}, indent=2))

    number = sum(name.encode()) * 1000
    lines_out = [edited(*lines)]
    for model, tokens in models:
        number += 1
        # One answer is written once per block, and counts once.
        lines_out += [used(number, model, tokens, timedelta(seconds=ago))] * 2
    for day, (model, tokens) in enumerate(week, 1):
        number += 1
        lines_out.append(used(number, model, tokens, timedelta(days=day)))
    (folder / "projects/-home-ana-shop/a.jsonl").write_text("".join(lines_out))

    for project in sessions:
        session = {"pid": 1, "cwd": f"/home/ana/{project}", "procStart": START}
        (folder / f"sessions/{project}.json").write_text(json.dumps(session))


OPUS, SONNET, HAIKU = "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"
scenario = sys.argv[1]
people = [
    (
        ".claude",
        {"displayName": "Ana", "organizationName": "Acme"},
        answer(
            "team",
            {
                "five_hour": window(62, 1.34),
                "seven_day": window(38, 90),
                "model_scoped": [{"display_name": "Opus", **window(51, 90)}],
                "extra_usage": {"is_enabled": True, "monthly_limit": 5000, "used_credits": 1200, "currency": "USD"},
            },
        ),
        [(OPUS, 3_400_000), (SONNET, 1_200_000), (HAIKU, 200_000)],
        [(OPUS, 9_000_000), (OPUS, 8_000_000), (SONNET, 9_200_000)],
        (312, 94),
        ["shop", "api"],
        0,
    ),
    (
        ".claude-study",
        {"displayName": "Ana", "organizationName": "ana's Organization"},
        answer("pro", {"five_hour": window(91, 0.7), "seven_day": window(45, 50)}),
        [(SONNET, 1_900_000), (HAIKU, 200_000)],
        [(SONNET, 6_900_000)],
        (88, 12),
        [],
        40,
    ),
    (
        ".claude-personal",
        {"displayName": "Ana", "organizationName": "ana's Organization"},
        answer("pro", {"five_hour": window(24, 3.08), "seven_day": window(71, 75)}),
        [(OPUS, 400_000), (SONNET, 300_000)],
        [(OPUS, 7_000_000), (SONNET, 6_300_000)],
        (41, 7),
        ["dotfiles"],
        20,
    ),
]

if scenario == "one":
    people = people[:1]
elif scenario == "many":
    people += [(f".claude-{name}", *people[1][1:]) for name in ("client", "lab", "school")]
elif scenario == "trouble":
    # A key of the API, limits that do not come, and a folder without a login.
    people[0] = (*people[0][:2], answer(None, None), *people[0][3:])
    people[1] = (*people[1][:2], answer("pro", None), *people[1][3:])
    people[2] = (*people[2][:2], "", [], [], (0, 0), [], 0)

for person in people:
    account(*person)
