#!/usr/bin/env python3
"""Writes the plugin's config.json (and password file) for a scenario.

default   cards of every type, one broken and one slow
heavy     answers of several megabytes that come late, and SQL of hundreds of kilobytes
crowd     many cards, all of them with more series than they draw
showcase  the cards of the README pictures: they fill the screen without scrolling
first     nothing configured
empty     a connection and no cards
badauth   a connection with the wrong password
legacy    the default data under the plugin's old id, to exercise the migration
"""

import json
import os
import sys
from pathlib import Path

from mock_grafana import COVERAGE, STATUS_BY_DAY, WARN, panel

LATENCY = [("green", None), ("orange", 135), ("red", 150)]
CARDS = [
    ("latency", panel(1, "timeseries", "Latency p95", "latency", "ms", LATENCY), {"span": 2}),
    ("load", panel(2, "gauge", "CPU load", "load", "percent", WARN), {}),
    ("queue", panel(3, "bargauge", "Queue usage", "queue", "percent", WARN), {}),
    ("energy", panel(4, "timeseries", "Energy by region", "energy", "watth"), {"span": 2}),
    ("reqs", panel(5, "stat", "Requests", "requests", "reqps"), {}),
    ("uptime", panel(6, "stat", "Uptime", "uptime", "percent"), {}),
    ("hosts", panel(7, "timeseries", "CPU by host", "hosts", "percent"), {}),
    ("gaps", panel(8, "timeseries", "Probes with gaps", "gaps", "ms"), {}),
    ("services", panel(9, "table", "Services", "services"), {"span": 2}),
    ("status", STATUS_BY_DAY, {"span": 3}),
    ("share", panel(13, "piechart", "Share by status", "share"), {}),
    ("months", panel(14, "barchart", "Invoices by month", "months"), {}),
    ("coverage", COVERAGE, {}),
    ("total", panel(16, "barchart", "Signups per day", "signups"), {}),
    ("broken", panel(10, "timeseries", "Broken query", "broken"), {}),
    ("slow", panel(11, "stat", "Slow query", "slow"), {}),
]


def sql(pid, kind, title):
    """A query that names thousands of values, as a variable with all of its options does."""
    sums = ", ".join(f"sum(t.updated_{n}) AS total_{n}" for n in range(3000))
    shops = ",".join(f"'shop {n}''s \\\\ {pid}'" for n in range(8000))
    text = f"SELECT month, {sums} FROM sales t WHERE shop IN ({shops}) GROUP BY 1"
    target = {"refId": "A", "rawSql": text, "format": "table", "rawQuery": True}
    return {**panel(pid, kind, title, ""), "datasource": {"uid": "pg", "type": "postgres"}, "targets": [target]}


HEAVY = [
    ("latency", panel(1, "timeseries", "Latency p95", "latency", "ms", LATENCY), {}),
    ("load", panel(2, "gauge", "CPU load", "load", "percent", WARN), {}),
    ("wide", panel(3, "timeseries", "CPU of every host", "wide", "percent"), {"span": 2}),
    ("long", panel(4, "stat", "Samples of a year", "long", "short"), {}),
    ("rows", panel(5, "table", "Long table", "rows"), {"span": 2}),
    ("bars", panel(6, "bargauge", "Load of every host", "wide", "percent", WARN), {}),
    ("sales", sql(7, "barchart", "Sales of every shop"), {}),
    ("sums", sql(8, "table", "Sums of every shop"), {}),
]
CROWD = [
    (f"wide{n}", panel(n, "timeseries", f"Hosts of cluster {n}", "wide", "percent"), {"span": 2 if n % 3 == 1 else 1})
    for n in range(1, 15)
]
SHOWCASE = {"latency", "load", "queue", "energy", "reqs", "uptime", "status"}


def normalized(raw):
    defaults = raw["fieldConfig"]["defaults"]
    steps = defaults.get("thresholds", {}).get("steps")
    return {
        "panelId": raw["id"],
        "type": raw["type"],
        "rawType": raw["type"],
        "supported": True,
        "title": raw["title"],
        "datasource": raw["datasource"],
        "targets": raw["targets"],
        "unit": defaults.get("unit"),
        "thresholds": [{k: v for k, v in s.items() if v is not None} for s in steps] if steps else None,
        "transformations": 0,
        "transforms": raw.get("transformations"),
        "isStacked": raw.get("options", {}).get("stacking") == "normal" or None,
        "isColored": "custom" in defaults or None,
        "overrides": {
            o["matcher"]["options"]: {"color": o["properties"][0]["value"]["fixedColor"]}
            for o in raw["fieldConfig"]["overrides"]
        },
    }


def card(name, raw, extra):
    spec = {k: v for k, v in normalized(raw).items() if v is not None}
    source = {
        "kind": "import",
        "uid": "ops",
        "slug": "operations",
        "panelId": raw["id"],
        "dashboardTitle": "Operations",
        "base": "http://127.0.0.1:3000",
        "version": 3,
        "checkedAt": 4102444800,
        "upstream": {"shape": 2, "spec": spec, "vars": [], "refresh": "10s"},
    }
    return {
        "id": f"c-{name}",
        "connection": "g-local",
        "source": source,
        "sync": "auto",
        "overrides": {},
        "vars": {},
        "span": 1,
        "height": "md",
        "colors": "theme",
        **extra,
    }


def main():
    scenario = sys.argv[1] or "default"
    if scenario == "data":  # NOX_DATA already brought its own
        return
    plugin = "8-six/noctalia-grafana" if scenario == "legacy" else "8-six/grafana"
    data = Path(os.environ["NOX_DATA_ROOT"]) / plugin
    data.mkdir(parents=True, exist_ok=True)
    if scenario == "first":
        return
    known = {"heavy": HEAVY, "crowd": CROWD}.get(scenario, CARDS)
    wanted = SHOWCASE if scenario == "showcase" else {c[0] for c in known}
    cards = [] if scenario == "empty" else [card(*c) for c in known if c[0] in wanted]
    connection = {
        "id": "g-local",
        "name": "Local Grafana",
        "url": "http://127.0.0.1:3000",
        "auth": "basic",
        "username": "admin",
        "secretStore": "file",
        "insecureTls": False,
    }
    config = {
        "version": 1,
        "connections": [connection],
        "cards": cards,
        "layout": {"columns": 2, "order": [c["id"] for c in cards]},
    }
    (data / "config.json").write_text(json.dumps(config, indent=2))
    secrets = data / "secrets"
    secrets.mkdir(mode=0o700, exist_ok=True)
    (secrets / "g-local").write_text("wrong" if scenario == "badauth" else "admin")


main()
