#!/usr/bin/env python3
"""A deterministic stand-in for the Grafana HTTP API, for the headless test container.

A panel's query text picks the data: "latency", "energy", "slow", "broken" and so on (see QUERIES).
GET /mock/<name> picks what the alert rules answer (see RULES). Every request is in /out/mock_grafana.log.
"""

import base64
import json
import math
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse

CREDENTIALS = "Basic " + base64.b64encode(b"admin:admin").decode()
POINTS = 240
DATASOURCES = {
    "Prometheus": {"uid": "prom", "type": "prometheus", "name": "Prometheus", "isDefault": True},
    "Warehouse": {"uid": "pg", "type": "postgres", "name": "Warehouse"},
}


def wave(i, seed, base, swing):
    """A smooth, repeatable wiggle around `base`."""
    x = i / POINTS
    return base + swing * (
        0.55 * math.sin(x * 7 + seed) + 0.25 * math.sin(x * 23 + seed * 3) + 0.12 * math.sin(x * 71 + seed * 7)
    )


def series(name, seed, base, swing, trend=0.0, gap=None):
    def value(i):
        if gap and gap[0] <= i / POINTS < gap[1]:
            return None
        return round(wave(i, seed, base, swing) + trend * i / POINTS, 3)

    return name, [value(i) for i in range(POINTS)]


def frame_series(start, end, name, values):
    times = [int(start + (end - start) * i / (len(values) - 1)) for i in range(len(values))]
    return {
        "schema": {"fields": [{"name": "Time", "type": "time"}, {"name": name, "type": "number"}]},
        "data": {"values": [times, values]},
    }


def frame_table(columns, rows):
    return {
        "schema": {"fields": [{"name": n, "type": t} for n, t in columns]},
        "data": {"values": [[row[i] for row in rows] for i in range(len(columns))]},
    }


SERVICES = [
    ["checkout", "healthy", 1284, 0.12],
    ["payments", "degraded", 861, 2.4],
    ["catalog", "healthy", 5310, 0.04],
    ["search", "healthy", 2977, 0.31],
    ["identity", "down", 0, 100],
    ["notifications", "healthy", 412, 0.0],
    ["warehouse-sync", "healthy", 96, 0.9],
]

QUERIES = {
    "latency": lambda: [series("p95", 1.3, 124, 9, 14)],
    "energy": lambda: [
        series("North", 0.4, 58, 5, 6),
        series("South", 2.1, 54, 4, 2),
        series("East", 3.9, 49, 6, -3),
        series("West", 5.2, 44, 3, 5),
    ],
    "hosts": lambda: [series(f"web-{n:02d}", n * 1.7, 30 + n * 6, 8) for n in range(1, 10)],
    "gaps": lambda: [series("probe", 0.8, 40, 10, 0, (0.3, 0.42)), series("backup", 4.0, 22, 5, 0, (0.7, 0.85))],
    "load": lambda: [series("load", 2.2, 62, 9)],
    "disk": lambda: [series("disk", 0.2, 88, 2, 4)],
    "requests": lambda: [series("requests", 0.9, 18200, 2600, 3900)],
    "queue": lambda: [
        series(n, s, b, 3)
        for n, s, b in [("billing", 1, 86), ("email", 2, 41), ("exports", 3, 93), ("webhooks", 4, 12)]
    ],
    "uptime": lambda: [series(n, s, b, 0.05) for n, s, b in [("API", 1, 99.95), ("Web", 2, 99.8), ("Jobs", 3, 97.2)]],
    "empty": lambda: [],
}


STATUSES = [
    ("Success", 900, "blue"),
    ("Processing error", 140, "red"),
    ("Not an invoice", 90, "green"),
    ("Duplicate", 45, "yellow"),
]
MONTHS = ["07/2026", "08/2026", "09/2026", "10/2026", "11/2026", "12/2026"]


def number(i, seed, base):
    return max(0, round(wave(i * 9, seed, base, base * 0.45)))


# Answers of several megabytes, which take their time: (seconds, answer). Made once, when asked for first.
def many(count, points):
    """As many series as a real dashboard, each with more samples than a card draws."""

    def made(start, end):
        frames = []
        for n in range(count):
            times = [int(start + (end - start) * i / points) for i in range(points)]
            values = [round(wave(i % POINTS, n, 50 + n, 9), 6) for i in range(points)]
            labels = {"instance": f"10.0.{n // 250}.{n % 250}:9100", "job": "node"}
            field = {"name": "Value", "type": "number", "labels": labels}
            frames.append(
                {"schema": {"fields": [{"name": "Time", "type": "time"}, field]}, "data": {"values": [times, values]}}
            )
        return frames

    return made


def long_table(count):
    columns = [(n, t) for n, t in [("id", "number"), ("day", "string"), ("who", "string"), ("note", "string")]]
    return lambda start, end: [
        frame_table(columns, [[i, f"{i % 28 + 1:02d}/12", f"user-{i}", f'text "{i}" [a] {{b}}'] for i in range(count)])
    ]


HEAVY = {
    "wide": (4, many(60, 1500)),
    "long": (9, many(1, 150000)),
    "rows": (6, long_table(40000)),
}
made = {}


def heavy(text, start, end):
    seconds, make = HEAVY[text]
    time.sleep(seconds)
    made[text] = made.get(text) or make(start, end)
    return made[text]


# Tables, as a SQL source answers: (columns, rows).
TABLES = {
    "services": lambda: (
        [("Service", "string"), ("Status", "string"), ("Requests", "number"), ("Errors %", "number")],
        SERVICES,
    ),
    "status": lambda: (
        [("day", "string"), ("status", "string"), ("amount", "number")],
        [[f"{d:02d}/12", name, number(d, s, base)] for d in range(1, 24) for s, (name, base, _) in enumerate(STATUSES)],
    ),
    "share": lambda: ([(name, "number") for name, _, _ in STATUSES], [[base * 23 for _, base, _ in STATUSES]]),
    "months": lambda: (
        [("month", "string"), ("Received", "number"), ("Processed", "number")],
        [[m, number(i, 1, 5200), number(i, 2, 4600)] for i, m in enumerate(MONTHS)],
    ),
    "coverage": lambda: (
        [("Distributor", "string"), ("Total", "number"), ("On time", "number")],
        [["North Energy", 1284, 98.2], ["Coastal", 861, 84.5], ["Highland Power", 640, 61.3], ["Metro", 512, 92.0]],
    ),
    "signups": lambda: (
        [("day", "string"), ("signups", "number")],
        [[f"{d:02d}/12", number(d, 5, 320)] for d in range(1, 31)],
    ),
}


def answer(query, start, end):
    text = str(query.get("expr") or query.get("rawSql") or "").strip()
    if text == "broken":
        return {"error": 'parse error at char 14: unexpected "}" in label matching, expected string', "status": 400}
    if text == "slow":
        time.sleep(6)
        text = "requests"
    if text.lower().startswith("select"):  # typed SQL: anything that groups by status or lists months
        text = "months" if query.get("format") == "table" else "energy"
    if text in HEAVY:
        return {"status": 200, "frames": heavy(text, start, end)}
    if text in TABLES:
        return {"status": 200, "frames": [frame_table(*TABLES[text]())]}
    data = QUERIES.get(text, QUERIES["latency"])()
    return {"status": 200, "frames": [frame_series(start, end, *s) for s in data]}


def panel(pid, kind, title, expr, unit=None, steps=None, **extra):
    defaults = {"unit": unit} if unit else {}
    if steps:
        defaults["thresholds"] = {"steps": [{"color": c, "value": v} for c, v in steps]}
    return {
        "id": pid,
        "type": kind,
        "title": title,
        "datasource": {"uid": "prom", "type": "prometheus"},
        "targets": [{"refId": "A", "expr": expr}],
        "fieldConfig": {"defaults": defaults, "overrides": []},
        **extra,
    }


WARN = [("green", None), ("orange", 70), ("red", 90)]
STATUS_BY_DAY = panel(
    12,
    "barchart",
    "Processed per day by status",
    "status",
    "short",
    options={"stacking": "normal"},
    transformations=[
        {"id": "groupingToMatrix", "options": {"rowField": "day", "columnField": "status", "valueField": "amount"}}
    ],
)
STATUS_BY_DAY["fieldConfig"]["overrides"] = [
    {
        "matcher": {"id": "byName", "options": name},
        "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": color}}],
    }
    for name, _, color in STATUSES
]
COVERAGE = panel(15, "table", "On-time capture", "coverage", None, [("red", None), ("orange", 80), ("green", 90)])
COVERAGE["fieldConfig"]["defaults"]["custom"] = {"cellOptions": {"type": "color-text"}}
DASHBOARDS = {
    "ops": {
        "title": "Operations",
        "folder": "Platform",
        "panels": [
            panel(1, "timeseries", "Latency p95", "latency", "ms", [("green", None), ("orange", 135), ("red", 150)]),
            panel(2, "gauge", "CPU load", "load", "percent", WARN),
            panel(3, "bargauge", "Queue usage", "queue", "percent", WARN),
            panel(4, "stat", "Requests", "requests", "reqps"),
            panel(5, "table", "Services", "services"),
            STATUS_BY_DAY,
            COVERAGE,
            panel(6, "nodeGraph", "Service map", "energy"),
        ],
    },
    "energy": {
        "title": "Energy by region",
        "folder": "Business",
        "panels": [panel(1, "timeseries", "Energy by region", "energy", "watth")],
    },
    "hosts": {
        "title": "Hosts",
        "folder": "Platform",
        "panels": [panel(1, "timeseries", "CPU by host", "hosts", "percent")],
    },
}


def rule(name, state, minutes, folder, group, instance=None, summary=None, severity=None, panel_id=None):
    """One rule as Grafana 12 answers it, with one instance unless it is normal."""
    at = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - minutes * 60))
    own = {"severity": severity} if severity else {}
    notes = {"summary": summary} if summary else {}
    if panel_id:
        notes |= {"__dashboardUid__": "ops", "__panelId__": str(panel_id)}
    labels = {"alertname": name, "grafana_folder": folder, **own, **(instance or {})}
    alert = {"labels": labels, "annotations": notes, "activeAt": at, "value": ""}
    uid = name.lower().replace(" ", "-")
    known = {"state": state, "name": name, "uid": uid, "type": "alerting", "labels": own, "annotations": notes}
    alerts = [] if state == "inactive" else [{**alert, "state": "Alerting" if state == "firing" else "Pending"}]
    return folder, group, {**known, "alerts": alerts}


LATENCY = (
    "Production",
    "API",
    {"service": "api"},
    "The p95 latency of the API is over 135 ms for more than 5 minutes.",
)
QUEUE = ("Production", "Queues", {"queue": "exports"}, "The exports queue is almost full.")
CALM = [rule(f"Check {i}", "inactive", 0, "Production", "Other") for i in range(1, 15)]
# What the alert rules answer: the rules, or the status of an error.
RULES = {
    "firing": lambda: [
        rule("High latency", "firing", 12, *LATENCY, "warning", 1),
        rule("Stuck queue", "firing", 3, *QUEUE, "critical", 3),
        rule("High memory", "pending", 0.7, "Production", "Hosts", {"host": "web-1"}),
        *CALM,
    ],
    "one": lambda: [rule("High latency", "firing", 12, *LATENCY, "warning", 1), *CALM],
    "many": lambda: [
        rule(f"Alert number {i}", "firing", i, "Production", "Hosts", {"host": f"web-{i}"}) for i in range(1, 26)
    ],
    "calm": lambda: CALM,
    "forbidden": lambda: 403,
    "missing": lambda: 404,
    "expired": lambda: 401,
    "down": lambda: 500,
}


def rules_answer(found):
    groups = {}
    for folder, group, entry in found:
        groups.setdefault((folder, group), []).append(entry)
    return {
        "status": "success",
        "data": {"groups": [{"name": g, "file": f, "folderUid": f, "rules": r} for (f, g), r in groups.items()]},
    }


class Handler(BaseHTTPRequestHandler):
    rules = "firing"

    def reply(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def authorized(self):
        if self.headers.get("Authorization") == CREDENTIALS:
            return True
        self.reply({"message": "Invalid username or password"}, 401)
        return False

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/api/health":
            return self.reply({"database": "ok", "version": "13.0.1"})
        if url.path.startswith("/mock/"):
            Handler.rules = url.path.rsplit("/", 1)[1]
            return self.reply({"rules": Handler.rules})
        if not self.authorized():
            return None
        if url.path == "/api/prometheus/grafana/api/v1/rules":
            found = RULES[Handler.rules]()
            return self.reply({"message": "No"}, found) if isinstance(found, int) else self.reply(rules_answer(found))
        if url.path == "/api/user":
            return self.reply({"login": "admin", "name": "Admin"})
        if url.path == "/api/frontend/settings":
            return self.reply({"datasources": DATASOURCES, "defaultDatasource": "Prometheus"})
        if url.path == "/api/search":
            text = parse_qs(url.query).get("query", [""])[0].lower()
            time.sleep(0.4)
            return self.reply(
                [
                    {"uid": uid, "title": d["title"], "folderTitle": d["folder"]}
                    for uid, d in DASHBOARDS.items()
                    if text in d["title"].lower()
                ]
            )
        if url.path.startswith("/api/dashboards/uid/"):
            board = DASHBOARDS.get(unquote(url.path.rsplit("/", 1)[1]))
            if board is None:
                return self.reply({"message": "Dashboard not found"}, 404)
            time.sleep(0.4)
            meta = {"slug": board["title"].lower().replace(" ", "-"), "folderTitle": board["folder"]}
            dashboard = {"title": board["title"], "panels": board["panels"], "version": 3, "refresh": "1m"}
            return self.reply({"dashboard": dashboard, "meta": meta})
        return self.reply({"message": "Not found"}, 404)

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if not self.authorized():
            return None
        if self.path != "/api/ds/query":
            return self.reply({"message": "The plugin only reads"}, 405)
        start, end = int(request["from"]), int(request["to"])
        results = {q["refId"]: answer(q, start, end) for q in request["queries"]}
        return self.reply({"results": results}, 400 if all("error" in r for r in results.values()) else 200)


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 3000), Handler).serve_forever()
