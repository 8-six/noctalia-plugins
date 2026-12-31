"""The addon that mitmproxy runs for the plugin.

It gives each browser profile a port of its own, tells the service about every request in short lines on standard output,
and takes commands as lines of JSON on standard input. What is too long for a line, or secret, goes to a file in
`devtools_dir` that only the user can read.
"""

import asyncio
import base64
import hashlib
import json
import os
import sys
import time

from cryptography import x509
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
from mitmproxy import ctx, http
from mitmproxy.proxy.mode_specs import UpstreamMode

MARK = "@devtools "
FLUSH_SECONDS = 0.25  # the host keeps 64 lines waiting, so requests go together
LINE_FLOWS = 40
MOST_FLOWS = 2000
MOST_PATH = 600
MOST_BODY = 400_000  # characters that the panel gets to see

KINDS = [
    ("json", "json"),
    ("html", "html"),
    ("javascript", "js"),
    ("css", "css"),
    ("image/", "image"),
    ("font", "font"),
    ("video/", "media"),
    ("audio/", "media"),
    ("event-stream", "stream"),
    ("xml", "xml"),
    ("text/", "text"),
]


def say(message):
    print(MARK + json.dumps(message, ensure_ascii=True, separators=(",", ":")), flush=True)


def kind_of(flow):
    if flow.websocket:
        return "ws"
    if not flow.response:
        return ""
    content_type = flow.response.headers.get("content-type", "").lower()
    return next((kind for mark, kind in KINDS if mark in content_type), "other")


def host_of(request):
    """With the port when it is not the usual one."""
    usual = 443 if request.scheme == "https" else 80
    return request.pretty_host if request.port == usual else f"{request.pretty_host}:{request.port}"


def milliseconds(start, end):
    return round((end - start) * 1000) if start and end and end >= start else None


def body_of(message):
    """The body as text, or a word for why there is none."""
    if message.raw_content is None:
        return {"size": 0, "missing": "streamed"}
    content = message.get_content(strict=False) or b""
    if b"\0" in content[:1024]:
        return {"size": len(content), "missing": "binary"}
    text = message.get_text(strict=False) or ""
    return {"size": len(content), "text": text[:MOST_BODY], "isCut": len(text) > MOST_BODY}


def headers_of(message):
    return [[name, value] for name, value in message.headers.items(multi=True)]


def key_of_authority():
    """What Chromium is told to trust: the hash of the public key."""
    path = os.path.join(os.path.expanduser(ctx.options.confdir), "mitmproxy-ca-cert.pem")
    with open(path, "rb") as file:
        key = x509.load_pem_x509_certificate(file.read()).public_key()
    return base64.b64encode(
        hashlib.sha256(key.public_bytes(Encoding.DER, PublicFormat.SubjectPublicKeyInfo)).digest()
    ).decode()


class Bridge:
    def __init__(self):
        self.logins = {}  # for the proxy behind this one, by port
        self.profiles = {}  # by port
        self.numbers = {}  # of the flows, by the id that mitmproxy gives
        self.flows = {}  # by number, the oldest first
        self.waiting = {}
        self.cookies = {}  # by profile, host and name
        self.changed = set()  # the profiles whose cookies are not in their file yet
        self.last = 0
        self.is_recording = True
        self.tasks = []

    def load(self, loader):
        loader.add_option("devtools_dir", str, "", "Where long answers go.")

    def running(self):
        self.tasks = [asyncio.create_task(self.listen()), asyncio.create_task(self.flush())]
        say({"ready": key_of_authority()})

    def done(self):
        for task in self.tasks:
            task.cancel()

    # Input

    async def listen(self):
        loop = asyncio.get_running_loop()
        reader = asyncio.StreamReader(limit=1 << 20)
        await loop.connect_read_pipe(lambda: asyncio.StreamReaderProtocol(reader), sys.stdin)
        while line := await reader.readline():
            answer = {"id": None}
            try:
                command = json.loads(line)
                answer["id"] = command.get("id")
                answer["value"] = await self.run(command)
            except Exception as error:  # a command that fails must not end the capture
                answer["problem"] = str(error) or type(error).__name__
            say({"answer": answer})

    async def run(self, command):
        value = command.get("value")
        actions = {
            "listen": self.set_ports,
            "record": self.set_recording,
            "clear": self.clear,
            "detail": self.detail,
            "forget": self.forget,
            "har": self.save_har,
        }
        answer = actions[command["op"]](value)
        return await answer if asyncio.iscoroutine(answer) else answer

    async def set_ports(self, listeners):
        modes = []
        for listener in listeners:
            upstream = listener.get("upstream")
            kind = f"upstream:{upstream}" if upstream else "regular"
            modes.append(f"{kind}@127.0.0.1:{int(listener['port'])}")
        self.profiles = {int(listener["port"]): listener["profile"] for listener in listeners}
        self.logins = {int(listener["port"]): listener["login"] for listener in listeners if listener.get("login")}
        for listener in listeners:
            self.cookies.setdefault(listener["profile"], self.read_cookies(listener["profile"]))
        ctx.options.update(mode=modes)
        server = ctx.master.addons.get("proxyserver")
        for _ in range(50):
            await asyncio.sleep(0.1)
            servers = list(server.servers)
            if len(servers) == len(modes) and all(one.is_running or one.last_exception for one in servers):
                break
        problems = [str(one.last_exception) for one in server.servers if one.last_exception]
        if problems:
            raise RuntimeError("; ".join(problems))

    def set_recording(self, is_recording):
        self.is_recording = bool(is_recording)

    def clear(self, _value):
        self.flows, self.numbers, self.waiting = {}, {}, {}
        ctx.master.commands.call("view.clear")

    def write(self, name, value):
        path = os.path.join(ctx.options.devtools_dir, name)
        with open(os.open(path + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as file:
            json.dump(value, file, ensure_ascii=False)
        os.replace(path + ".tmp", path)

    def detail(self, number):
        flow = self.flows[number]
        request, response, server = flow.request, flow.response, flow.server_conn
        is_new = (server.timestamp_start or 0) >= request.timestamp_start
        self.write(
            "detail.json",
            {
                "number": number,
                "request": {
                    "method": request.method,
                    "url": request.pretty_url,
                    "version": request.http_version,
                    "headers": headers_of(request),
                    "body": body_of(request),
                },
                "response": response
                and {
                    "status": response.status_code,
                    "version": response.http_version,
                    "headers": headers_of(response),
                    "body": body_of(response),
                },
                "timings": {
                    "connect": milliseconds(server.timestamp_start, server.timestamp_tcp_setup) if is_new else None,
                    "tls": milliseconds(server.timestamp_tcp_setup, server.timestamp_tls_setup) if is_new else None,
                    "wait": milliseconds(request.timestamp_end, response.timestamp_start) if response else None,
                    "receive": milliseconds(response.timestamp_start, response.timestamp_end) if response else None,
                },
                "tls": {"version": server.tls_version, "cipher": server.cipher},
                "problem": flow.error and flow.error.msg,
            },
        )

    def read_cookies(self, profile):
        try:
            with open(os.path.join(ctx.options.devtools_dir, f"cookies-{profile}.json")) as file:
                return json.load(file)
        except (OSError, ValueError):
            return {}

    def forget(self, profile):
        self.cookies.pop(profile, None)
        self.changed.discard(profile)

    def save_har(self, name):
        path = os.path.join(ctx.options.devtools_dir, os.path.basename(name))
        ctx.master.commands.call("save.har", list(self.flows.values()), path)
        os.chmod(path, 0o600)
        return path

    # Output

    def profile_of(self, flow):
        return self.profiles.get(flow.client_conn.sockname[1], "")

    def tell(self, flow, now=None):
        number = self.numbers.get(flow.id)
        if number is None:
            return
        request, response = flow.request, flow.response
        self.waiting[number] = {
            "number": number,
            "profile": self.profile_of(flow),
            "method": request.method,
            "scheme": request.scheme,
            "host": host_of(request),
            "path": request.path[:MOST_PATH],
            "status": response.status_code if response else None,
            "kind": kind_of(flow),
            "size": len(response.raw_content or b"") if response else None,
            "startedAt": round(request.timestamp_start * 1000),
            "duration": milliseconds(request.timestamp_start, now),
            "problem": flow.error.msg if flow.error else None,
        }

    async def flush(self):
        while True:
            await asyncio.sleep(FLUSH_SECONDS)
            batch = list(self.waiting.values())
            self.waiting = {}
            for start in range(0, len(batch), LINE_FLOWS):
                say({"flows": batch[start : start + LINE_FLOWS]})
            for profile in self.changed & self.cookies.keys():
                self.write(f"cookies-{profile}.json", self.cookies[profile])
            self.changed = set()

    # What mitmproxy calls

    def request(self, flow: http.HTTPFlow):
        self.keep_cookies(flow)
        if not self.is_recording:
            return
        self.last += 1
        number = str(self.last)
        self.numbers[flow.id], self.flows[number] = number, flow
        if len(self.flows) > MOST_FLOWS:
            oldest = self.flows.pop(next(iter(self.flows)))
            self.numbers.pop(oldest.id, None)
            ctx.master.commands.call("view.flows.remove", [oldest])
        self.tell(flow)

    def response(self, flow: http.HTTPFlow):
        self.keep_cookies(flow)
        self.tell(flow, flow.response.timestamp_end or time.time())

    def error(self, flow: http.HTTPFlow):
        self.tell(flow, time.time())

    def requestheaders(self, flow: http.HTTPFlow):
        if flow.request.scheme == "http" and isinstance(flow.client_conn.proxy_mode, UpstreamMode):
            self.log_in(flow)

    def http_connect_upstream(self, flow: http.HTTPFlow):
        self.log_in(flow)

    def log_in(self, flow):
        login = self.logins.get(flow.client_conn.sockname[1])
        if login:
            flow.request.headers["proxy-authorization"] = "Basic " + base64.b64encode(login.encode()).decode()

    def keep_cookies(self, flow):
        news = {}
        if not flow.response:
            news = dict(flow.request.cookies.items(multi=True))
        elif "set-cookie" in flow.response.headers:
            for name, (value, attributes) in flow.response.cookies.items(multi=True):
                news[name] = None if attributes.get("max-age") == "0" else value
        if not news:
            return
        profile = self.profile_of(flow)
        jar = self.cookies.setdefault(profile, {}).setdefault(flow.request.pretty_host, {})
        for name, value in news.items():
            if value is None:
                jar.pop(name, None)
            else:
                jar[name] = value
        self.changed.add(profile)


addons = [Bridge()]
