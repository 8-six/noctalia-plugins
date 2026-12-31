"""What the user wants changed in the requests that pass: blocked, answered here, delayed, or sent elsewhere."""

import asyncio
import fnmatch
import mimetypes
import os

from mitmproxy import http

BLOCKED = "blocked by a rule"


def words(text):
    return [word.strip().lower() for word in text.split(",") if word.strip()]


class Rules:
    def __init__(self):
        self.rules = []
        self.hits = {}  # by the id of the rule
        self.has_news = False

    def set(self, rules):
        self.rules = [{**rule, "patterns": words(rule["match"])} for rule in rules]

    def count(self, rule):
        self.hits[rule["id"]] = self.hits.get(rule["id"], 0) + 1
        self.has_news = True

    def matching(self, *names):
        for rule in self.rules:
            if any(fnmatch.fnmatchcase(name.lower(), pattern) for pattern in rule["patterns"] for name in names):
                yield rule

    async def request(self, flow: http.HTTPFlow):
        """Returns the kinds that were applied. One that answers ends the search."""
        request = flow.request
        path = request.path.partition("?")[0]
        host = request.pretty_host
        applied = []
        for rule in self.matching(host, path, host + path, request.pretty_url):
            if rule["kind"] == "dns":
                continue
            self.count(rule)
            applied.append(rule["kind"])
            await getattr(self, rule["kind"])(flow, rule["value"])
            if flow.response or not flow.killable:
                break
        return applied

    def address_of(self, host):
        for rule in self.matching(host):
            if rule["kind"] == "dns":
                self.count(rule)
                return rule["value"]
        return None

    # Each kind

    async def block(self, flow, _value):
        flow.kill()

    async def header(self, flow, value):
        name, _, content = value.partition(":")
        if content.strip():
            flow.request.headers[name.strip()] = content.strip()
        else:
            flow.request.headers.pop(name.strip(), None)

    async def delay(self, _flow, value):
        await asyncio.sleep(int(value) / 1000)

    async def status(self, flow, value):
        flow.response = http.Response.make(int(value), b"", {"x-devtools": "rule"})

    async def file(self, flow, value):
        path = os.path.expanduser(value)
        kind = mimetypes.guess_type(path)[0] or "text/plain"
        try:
            with open(path, "rb") as file:
                content = file.read()
        except OSError as error:
            flow.response = http.Response.make(502, f"devtools: {error}", {"content-type": "text/plain"})
            return
        # The page may be of another host than the answer that this one stands in for.
        headers = {"content-type": kind, "x-devtools": "rule"}
        origin = flow.request.headers.get("origin")
        if origin:
            headers |= {"access-control-allow-origin": origin, "access-control-allow-credentials": "true"}
        flow.response = http.Response.make(200, content, headers)
