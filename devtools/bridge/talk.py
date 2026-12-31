"""Talks to a server that sends messages: `talk.py SETTINGS`, a file of JSON with the address, the headers and the proxy.

It speaks WebSocket, and listens to server-sent events. What it hears comes out as lines of JSON, a few times a second at
most, since the shell loses lines that come all at once. "send FILE" at its input sends what the file has, and "close" ends
the talk. It needs nothing but Python.
"""

import base64
import hashlib
import http.client
import json
import os
import secrets
import socket
import ssl
import struct
import sys
import threading
import time
import urllib.parse

CONNECT_SECONDS = 15
SAY_SECONDS = 0.1
MOST_LINE = 60000  # bytes, under what the shell takes as a line
MOST_LINES = 10  # that come out at once
MOST_WAITING = 1000  # messages; the oldest go when a server is faster than that
MOST_MESSAGE = 64 * 1024 * 1024
MOST_REDIRECTS = 5
GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"  # of RFC 6455
TEXT, BINARY, CLOSE, PING, PONG = 1, 2, 8, 9, 10


class Refused(Exception):
    """The other side said no, in words for the user."""


class Mouth:
    """Collects what there is to say, and says it in order."""

    def __init__(self):
        self.waiting, self.skipped, self.guard = [], 0, threading.Lock()
        self.speaking = threading.Lock()

    def hear(self, content, is_sent=False, kind=""):
        size = len(content) if isinstance(content, bytes) else len(content.encode())
        text = content.hex(" ") if isinstance(content, bytes) else content
        kind = "binary" if isinstance(content, bytes) else kind
        message = {"isSent": is_sent, "t": round(time.time() * 1000), "size": size, "kind": kind, "text": text}
        with self.guard:
            self.waiting.append(message)
            if len(self.waiting) > MOST_WAITING:
                self.waiting.pop(0)
                self.skipped += 1

    def say(self, **message):
        self.flush(None)
        with self.speaking:
            print(json.dumps(message, ensure_ascii=False), flush=True)

    def flush(self, most=MOST_LINES):
        with self.speaking:
            while self.waiting and most != 0:
                with self.guard:
                    line, skipped = self.line(), self.skipped
                    self.skipped = 0
                print(json.dumps({"messages": line, "skipped": skipped}, ensure_ascii=False), flush=True)
                most = most and most - 1

    def line(self):
        """The next messages that fit in a line. One that does not fit alone is cut."""
        line, size = [], 0
        while self.waiting:
            message = self.waiting[0]
            own = len(json.dumps(message, ensure_ascii=False).encode())
            if line and size + own > MOST_LINE:
                break
            while own > MOST_LINE:
                message["text"], message["isCut"] = message["text"][: len(message["text"]) * 2 // 3], True
                own = len(json.dumps(message, ensure_ascii=False).encode())
            line.append(self.waiting.pop(0))
            size += own
        return line

    def keep_talking(self):
        while True:
            time.sleep(SAY_SECONDS)
            self.flush()


mouth = Mouth()


# The way there


def secure(own, host, trust):
    context = ssl.create_default_context()
    if trust:
        context.load_verify_locations(trust)
    context.set_alpn_protocols(["http/1.1"])
    return context.wrap_socket(own, server_hostname=host)


def take(own, count):
    data = b""
    while len(data) < count:
        part = own.recv(count - len(data))
        if not part:
            raise Refused("the proxy hung up")
        data += part
    return data


def through_http(own, proxy, host, port):
    place = f"[{host}]:{port}" if ":" in host else f"{host}:{port}"
    lines = [f"CONNECT {place} HTTP/1.1", f"Host: {place}"]
    if proxy.get("user"):
        login = base64.b64encode(f"{proxy['user']}:{proxy.get('password', '')}".encode()).decode()
        lines.append(f"Proxy-Authorization: Basic {login}")
    own.sendall(("\r\n".join(lines) + "\r\n\r\n").encode())
    answer = b""
    while not answer.endswith(b"\r\n\r\n") and len(answer) < 65536:
        answer += take(own, 1)  # no more than the answer, since what follows is of the server
    status = answer.split(b"\r\n")[0].decode("latin-1")
    if status.split()[1:2] != ["200"]:
        raise Refused(f"proxy: {status}")


def through_socks(own, proxy, host, port):
    """SOCKS 5, which looks up the name at the other end."""
    has_login = bool(proxy.get("user"))
    own.sendall(b"\x05\x02\x00\x02" if has_login else b"\x05\x01\x00")
    way = take(own, 2)[1]
    if way == 2 and has_login:
        user, password = proxy["user"].encode(), proxy.get("password", "").encode()
        own.sendall(b"\x01" + bytes([len(user)]) + user + bytes([len(password)]) + password)
        if take(own, 2)[1] != 0:
            raise Refused("proxy: the user or the password is wrong")
    elif way != 0:
        raise Refused("proxy: it asks for a password")
    name = host.encode("idna")
    own.sendall(b"\x05\x01\x00\x03" + bytes([len(name)]) + name + struct.pack("!H", port))
    _, status, _, kind = take(own, 4)
    if status != 0:
        raise Refused(f"proxy: SOCKS error {status}")
    take(own, {1: 4, 4: 16}.get(kind) or take(own, 1)[0])
    take(own, 2)


def connect(url, settings):
    is_secure = url.scheme in ("https", "wss")
    port = url.port or (443 if is_secure else 80)
    proxy = settings.get("proxy")
    if proxy and proxy["scheme"] not in ("http", "https", "socks5", "socks5h"):
        raise Refused(f"proxy: {proxy['scheme']} does not work here")
    place = (proxy["host"], int(proxy["port"])) if proxy else (url.hostname, port)
    own = socket.create_connection(place, CONNECT_SECONDS)
    own.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    if proxy:
        if proxy["scheme"] == "https":
            own = secure(own, proxy["host"], settings.get("trust"))
        go = through_socks if proxy["scheme"].startswith("socks") else through_http
        go(own, proxy, url.hostname, port)
    return secure(own, url.hostname, settings.get("trust")) if is_secure else own


def ask(own, url, settings, extra):
    """Sends the request. What the user wrote goes before what every such request has."""
    given = settings.get("headers", [])
    names = {name.lower() for name, _ in given}
    path = urllib.parse.quote(url.path or "/", safe="/%:@!$&'()*+,;=-._~") + (f"?{url.query}" if url.query else "")
    headers = [("Host", url.netloc.rpartition("@")[2])] if "host" not in names else []
    headers += [tuple(one) for one in given] + [one for one in extra if one[0].lower() not in names]
    lines = [f"GET {path} HTTP/1.1"] + [f"{name}: {value}" for name, value in headers]
    own.sendall(("\r\n".join(lines) + "\r\n\r\n").encode())


# WebSocket


class WebSocket:
    def __init__(self, own, reader):
        self.own, self.reader, self.guard = own, reader, threading.Lock()
        self.is_closing = False

    def send(self, kind, data):
        mask = secrets.token_bytes(4)
        size = len(data)
        if size < 126:
            head = struct.pack("!BB", 0x80 | kind, 0x80 | size)
        elif size < 65536:
            head = struct.pack("!BBH", 0x80 | kind, 0x80 | 126, size)
        else:
            head = struct.pack("!BBQ", 0x80 | kind, 0x80 | 127, size)
        # As one large number, which is many times faster than octet by octet.
        whole = int.from_bytes((mask * (size // 4 + 1))[:size], "big") ^ int.from_bytes(data, "big")
        with self.guard:
            self.own.sendall(head + mask + whole.to_bytes(size, "big"))

    def close(self):
        self.is_closing = True
        self.send(CLOSE, struct.pack("!H", 1000))

    def take(self, count):
        data = self.reader.read(count)
        if len(data) < count:
            raise EOFError
        return data

    def frame(self):
        first, second = self.take(2)
        size = second & 127
        if size == 126:
            size = struct.unpack("!H", self.take(2))[0]
        elif size == 127:
            size = struct.unpack("!Q", self.take(8))[0]
        if size > MOST_MESSAGE:
            raise Refused("the message is too large")
        if second & 128:
            raise Refused("the server masks its messages, which the protocol forbids")
        return first >> 7, first & 15, self.take(size)

    def listen(self):
        """Until it ends. Returns the code and the reason of the other side."""
        kind, parts = None, []
        while True:
            is_last, code, data = self.frame()
            if code == CLOSE:
                if not self.is_closing:
                    self.send(CLOSE, data[:2])
                number = struct.unpack("!H", data[:2])[0] if len(data) >= 2 else 1005
                return number, data[2:].decode("utf-8", "replace")
            if code == PING:
                self.send(PONG, data)
            elif code in (0, TEXT, BINARY):
                kind = code or kind
                parts.append(data)
                if sum(map(len, parts)) > MOST_MESSAGE:
                    raise Refused("the message is too large")
                if is_last:
                    whole = b"".join(parts)
                    mouth.hear(whole.decode("utf-8", "replace") if kind == TEXT else whole)
                    parts = []


def open_socket(settings):
    url = urllib.parse.urlsplit(settings["url"])
    own = connect(url, settings)
    key = base64.b64encode(secrets.token_bytes(16))
    scheme = "https" if url.scheme in ("wss", "https") else "http"
    ask(
        own,
        url,
        settings,
        [
            ("Origin", f"{scheme}://{url.netloc.rpartition('@')[2]}"),
            ("Upgrade", "websocket"),
            ("Connection", "Upgrade"),
            ("Sec-WebSocket-Key", key.decode()),
            ("Sec-WebSocket-Version", "13"),
        ],
    )
    reader = own.makefile("rb")
    status = reader.readline(65536).decode("latin-1").strip()
    headers = http.client.parse_headers(reader)
    if status.split()[1:2] != ["101"]:
        raise Refused(status or "the server hung up")
    wanted = base64.b64encode(hashlib.sha1(key + GUID).digest()).decode()
    if headers.get("Sec-WebSocket-Accept", "").strip() != wanted:
        raise Refused("the server does not speak WebSocket")
    own.settimeout(None)
    mouth.say(open=headers.get("Sec-WebSocket-Protocol", ""))
    return WebSocket(own, reader)


# Server-sent events


def open_events(settings):
    address = settings["url"]
    for _ in range(MOST_REDIRECTS + 1):
        url = urllib.parse.urlsplit(address)
        own = connect(url, settings)
        ask(own, url, settings, [("Accept", "text/event-stream"), ("Cache-Control", "no-cache")])
        answer = http.client.HTTPResponse(own)
        answer.begin()
        place = answer.getheader("Location")
        if answer.status not in (301, 302, 303, 307, 308) or not place:
            break
        next_one = urllib.parse.urljoin(address, place)
        # What logs in at one site is not for another.
        if urllib.parse.urlsplit(next_one).netloc != url.netloc:
            private = ("cookie", "authorization")
            settings["headers"] = [one for one in settings.get("headers", []) if one[0].lower() not in private]
        address = next_one
        own.close()
    kind = (answer.getheader("Content-Type") or "").split(";")[0].strip()
    if answer.status != 200 or kind != "text/event-stream":
        raise Refused(f"HTTP {answer.status} {answer.reason} · {kind or '–'}")
    own.settimeout(None)
    mouth.say(open="")
    return answer


def lines_of(answer):
    """The lines of the stream, which may end with either or both of two characters."""
    rest = b""
    while True:
        part = answer.read1(65536)
        rest += part
        if not part:
            return
        # A return at the end may be the first half of an end.
        whole, held = (rest[:-1], rest[-1:]) if rest.endswith(b"\r") else (rest, b"")
        *lines, tail = whole.replace(b"\r\n", b"\n").replace(b"\r", b"\n").split(b"\n")
        rest = tail + held
        yield from (line.decode("utf-8", "replace") for line in lines)
        if len(rest) > MOST_MESSAGE:
            raise Refused("the message is too large")


def listen_to_events(answer):
    name, data = "", []
    for line in lines_of(answer):
        if not line:
            if data:
                mouth.hear("\n".join(data), kind=name or "message")
            name, data = "", []
            continue
        field, _, value = line.partition(":")
        value = value.removeprefix(" ")
        if field == "data":
            data.append(value)
        elif field == "event":
            name = value


# What the plugin asks for


def obey(talk):
    for line in sys.stdin:
        order, _, path = line.strip().partition(" ")
        try:
            if order == "send" and talk:
                with open(path, encoding="utf-8") as file:
                    content = file.read()
                os.remove(path)
                talk.send(TEXT, content.encode())
                mouth.hear(content, is_sent=True)
            elif order == "close" and talk:
                talk.close()
            elif order == "close":
                break
        except OSError:
            break
    leave()


def leave():
    mouth.flush(None)
    os._exit(0)


def main():
    with open(sys.argv[1], encoding="utf-8") as file:
        settings = json.load(file)
    threading.Thread(target=mouth.keep_talking, daemon=True).start()
    try:
        if settings["kind"] == "events":
            answer = open_events(settings)
            threading.Thread(target=obey, args=(None,), daemon=True).start()
            listen_to_events(answer)
            mouth.say(closed="")
        else:
            talk = open_socket(settings)
            threading.Thread(target=obey, args=(talk,), daemon=True).start()
            code, reason = talk.listen()
            mouth.say(closed=f"{code} {reason}".strip())
    except (EOFError, http.client.IncompleteRead):
        mouth.say(closed="")
    except Refused as error:
        mouth.say(problem=str(error))
    except ssl.SSLCertVerificationError as error:
        mouth.say(problem=error.verify_message)
    except (OSError, ValueError, http.client.HTTPException) as error:
        mouth.say(problem=getattr(error, "strerror", None) or str(error) or type(error).__name__)
    leave()


if __name__ == "__main__":
    main()
