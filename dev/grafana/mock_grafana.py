#!/usr/bin/env python3
"""A deterministic stand-in for the Grafana HTTP API, for the headless test container.

A panel's query text picks the data: "latency", "energy", "slow", "broken" and so on (see QUERIES).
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
        series(n, s, b, 3) for n, s, b in [("billing", 1, 86), ("email", 2, 41), ("exports", 3, 93), ("webhooks", 4, 12)]
    ],
    "uptime": lambda: [series(n, s, b, 0.05) for n, s, b in [("API", 1, 99.95), ("Web", 2, 99.8), ("Jobs", 3, 97.2)]],
    "empty": lambda: [],
}


def answer(query, start, end):
    text = str(query.get("expr") or query.get("rawSql") or "").strip()
    if text == "broken":
        return {"error": 'parse error at char 14: unexpected "}" in label matching, expected string', "status": 400}
    if text == "slow":
        time.sleep(6)
        text = "requests"
    if text == "services":
        columns = [("Service", "string"), ("Status", "string"), ("Requests", "number"), ("Errors %", "number")]
        return {"status": 200, "frames": [frame_table(columns, SERVICES)]}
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
            panel(6, "nodeGraph", "Service map", "energy"),
        ],
    },
    "energy": {
        "title": "Energy by region",
        "folder": "Business",
        "panels": [panel(1, "timeseries", "Energy by region", "energy", "watth")],
    },
    "hosts": {"title": "Hosts", "folder": "Platform", "panels": [panel(1, "timeseries", "CPU by host", "hosts", "percent")]},
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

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
        if not self.authorized():
            return None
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
        start, end = int(request["from"]), int(request["to"])
        results = {q["refId"]: answer(q, start, end) for q in request["queries"]}
        return self.reply({"results": results}, 400 if all("error" in r for r in results.values()) else 200)


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 3000), Handler).serve_forever()
