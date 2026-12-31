"""Looks at a host from here: `host.py NAME [PORT] [--trust FILE]`, or `host.py --compare NAME`.

It says what it finds as soon as it does, one line of JSON at a time. It needs nothing but Python, and no rights that
other programs of the user lack.
"""

import argparse
import concurrent.futures
import ipaddress
import json
import os
import secrets
import socket
import ssl
import struct
import tempfile
import threading
import time

RESOLVERS = ["/run/systemd/resolve/resolv.conf", "/etc/resolv.conf"]
OTHERS = ["1.1.1.1", "8.8.8.8", "9.9.9.9"]  # to compare with the ones of the system
KINDS = {"A": 1, "NS": 2, "CNAME": 5, "MX": 15, "TXT": 16, "AAAA": 28}
SHOWN = ["A", "AAAA", "CNAME", "MX", "NS"]
PORTS = [22, 80, 443, 8080, 8443]
DNS_SECONDS, CONNECT_SECONDS, HOP_SECONDS = 2, 3, 1.5
PINGS, PING_SECONDS = 30, 0.5
MOST_HOPS = 24
MOST_NAMES = 20
TRACE_PORT = 33434  # where nothing listens, so that the host itself says so
IP_RECVERR = 11  # Linux gives the answers of the way to the socket, without rights for raw ones
ERROR = struct.Struct("=IBBBBII4x4s")  # sock_extended_err, and the address of who sent it

printing = threading.Lock()


def say(**message):
    with printing:
        print(json.dumps(message), flush=True)


# Names


def servers():
    for path in RESOLVERS:
        try:
            with open(path, encoding="utf-8") as file:
                found = [line.split()[1] for line in file if line.startswith("nameserver ")]
        except (OSError, IndexError):
            continue
        if found:
            return found
    return []


def read_name(data, at):
    """The name at a position, and the position after it. A part may be somewhere else, before it."""
    labels, after = [], None
    for _ in range(128):
        size = data[at]
        if size >= 0xC0:
            after = after or at + 2
            at = (size & 0x3F) << 8 | data[at + 1]
        elif size:
            labels.append(data[at + 1 : at + 1 + size].decode("ascii", "replace"))
            at += size + 1
        else:
            return ".".join(labels), after or at + 1
    raise ValueError("a name without an end")


def read_value(kind, data, at, size):
    if kind in ("A", "AAAA"):
        return str(ipaddress.ip_address(data[at : at + size]))
    if kind == "MX":
        return read_name(data, at + 2)[0]
    if kind == "TXT":
        parts, end = [], at + size
        while at < end:
            parts.append(data[at + 1 : at + 1 + data[at]].decode("utf-8", "replace"))
            at += data[at] + 1
        return "".join(parts)
    return read_name(data, at)[0]


def exchange(server, question, is_long=False):
    family = socket.AF_INET6 if ":" in server else socket.AF_INET
    with socket.socket(family, socket.SOCK_STREAM if is_long else socket.SOCK_DGRAM) as own:
        own.settimeout(DNS_SECONDS)
        own.connect((server, 53))
        if not is_long:
            own.send(question)
            answer = own.recv(4096)
            is_cut = answer[2] & 0x02
            return exchange(server, question, True) if is_cut else answer
        own.sendall(struct.pack("!H", len(question)) + question)
        with own.makefile("rb") as stream:
            return stream.read(struct.unpack("!H", stream.read(2))[0])


def ask(server, name, kind):
    """The values of one kind, from one server."""
    number = secrets.randbelow(65536)
    question = struct.pack("!6H", number, 0x0100, 1, 0, 0, 0)
    for label in name.encode("idna").rstrip(b".").split(b"."):
        question += bytes([len(label)]) + label
    question += struct.pack("!x2H", KINDS[kind], 1)
    answer = exchange(server, question)
    if struct.unpack("!H", answer[:2])[0] != number:
        raise ValueError("an answer to something else")
    count, at = struct.unpack("!H", answer[6:8])[0], len(question)
    values = []
    for _ in range(count):
        _, at = read_name(answer, at)
        found, _, _, size = struct.unpack("!2HIH", answer[at : at + 10])
        at += 10
        if found == KINDS[kind]:
            values.append(read_value(kind, answer, at, size))
        at += size
    return values


def ask_any(name, kind):
    """From the first server that answers. Also which one, and how long it took."""
    for server in servers():
        start = time.monotonic()
        try:
            return ask(server, name, kind), server, round((time.monotonic() - start) * 1000)
        except (OSError, ValueError, IndexError, struct.error):
            continue
    return [], "", 0


def look_up(name, pool):
    answers = dict(zip(SHOWN, pool.map(lambda kind: ask_any(name, kind), SHOWN)))
    records = [{"kind": kind, "value": value} for kind in SHOWN for value in sorted(answers[kind][0])]
    _, server, duration = answers["A"]
    say(dns={"records": records, "server": server, "ms": duration})


def compare(name, pool):
    own = servers()[:1]

    def addresses(server):
        try:
            return sorted(ask(server, name, "A"))
        except (OSError, ValueError, IndexError, struct.error):
            return None

    asked = own + [server for server in OTHERS if server not in own]
    answers = pool.map(addresses, asked)
    say(compared=[{"server": server, "addresses": found} for server, found in zip(asked, answers) if found is not None])


def owner_of(address):
    """Whose network it is, as Team Cymru answers through the DNS."""
    own = ipaddress.ip_address(address)
    if not own.is_global:
        return None
    if own.version == 4:
        name = ".".join(reversed(address.split("."))) + ".origin.asn.cymru.com"
    else:
        name = ".".join(reversed(own.exploded.replace(":", ""))) + ".origin6.asn.cymru.com"
    found = [one.split("|") for one in ask_any(name, "TXT")[0]]
    if not found or len(found[0]) < 3:
        return None
    number = found[0][0].split()[0]
    names = ask_any(f"AS{number}.asn.cymru.com", "TXT")[0]
    title = names[0].split("|")[-1].strip() if names else ""
    return {"network": f"AS{number}", "name": title, "range": found[0][1].strip(), "country": found[0][2].strip()}


def owner(address):
    found = owner_of(address)
    if found:
        say(owner=found)


def owners(addresses, pool):
    def of(address):
        try:
            return owner_of(address)
        except (OSError, ValueError, IndexError, struct.error):
            return None

    asked = sorted(set(addresses.split(",")))
    say(owners={address: found for address, found in zip(asked, pool.map(of, asked)) if found})


# Ports and the certificate


def connect(address, port):
    start = time.monotonic()
    with socket.create_connection((address, port), CONNECT_SECONDS):
        return round((time.monotonic() - start) * 1000)


def knock(address, port):
    try:
        return {"number": port, "isOpen": True, "ms": connect(address, port)}
    except OSError:
        return {"number": port, "isOpen": False}


def common_name(parts):
    names = dict(pair for part in parts for pair in part)
    return names.get("organizationName") or names.get("commonName") or ""


def decode(certificate):
    """Python reads the parts of a certificate only when it trusts it, or from a file with a function of its tests."""
    with tempfile.NamedTemporaryFile("w", suffix=".pem") as file:
        file.write(ssl.DER_cert_to_PEM_cert(certificate))
        file.flush()
        return ssl._ssl._test_decode_cert(file.name)


def shake(name, address, port, context):
    context.set_alpn_protocols(["h2", "http/1.1"])
    with socket.create_connection((address, port), CONNECT_SECONDS) as own:
        with context.wrap_socket(own, server_hostname=name) as secure:
            return secure.getpeercert(), secure.getpeercert(True), secure.version(), secure.selected_alpn_protocol()


def certificate(name, address, port, trust):
    context, problem = ssl.create_default_context(), ""
    if trust:
        context.load_verify_locations(trust)
    try:
        parts, _, version, protocol = shake(name, address, port, context)
    except ssl.SSLCertVerificationError as error:
        problem = error.verify_message
        context = ssl.create_default_context()
        context.check_hostname, context.verify_mode = False, ssl.CERT_NONE
        _, content, version, protocol = shake(name, address, port, context)
        parts = decode(content)
    subject = dict(pair for part in parts.get("subject", ()) for pair in part)
    names = [value for kind, value in parts.get("subjectAltName", ()) if kind in ("DNS", "IP Address")]
    say(
        certificate={
            "name": subject.get("commonName", names[0] if names else ""),
            "names": names[:MOST_NAMES],
            "issuer": common_name(parts.get("issuer", ())),
            "ends": ssl.cert_time_to_seconds(parts["notAfter"]),
            "version": version,
            "protocol": protocol or "",
            "problem": problem,
        }
    )


# The way there


def echo(own, address, number):
    """One ping. The kernel fills in the checksum and the number of the sender."""
    start = time.monotonic()
    own.sendto(struct.pack("!BBHHH", 8, 0, 0, 0, number) + b"devtools", (address, 0))
    while True:
        own.settimeout(max(0.01, start + 2 * PING_SECONDS - time.monotonic()))
        answer = own.recv(1024)
        if answer[0] == 0 and struct.unpack("!H", answer[6:8])[0] == number:
            return round((time.monotonic() - start) * 1000, 1)


def ping(address, open_port):
    try:
        own = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_ICMP) if ":" not in address else None
    except OSError:
        own = None
    if own:
        with own:
            if repeat("icmp", lambda number: echo(own, address, number)):
                return
    if open_port:
        repeat("tcp", lambda _number: connect(address, open_port))


def repeat(way, try_once):
    """Again and again, unless nothing comes back at the beginning. Says whether something did."""
    has_answered = False
    for number in range(PINGS):
        start = time.monotonic()
        try:
            duration = try_once(number)
            has_answered = True
        except OSError:
            duration = None
        if has_answered:
            say(ping={"by": way, "ms": duration, "lost": duration is None})
        elif number == 2:
            return False
        time.sleep(max(0, start + PING_SECONDS - time.monotonic()))
    return has_answered


def hop(address, number):
    """Who answers when a packet may go only so far. Also whether that was the end of the way."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as own:
        own.setsockopt(socket.IPPROTO_IP, IP_RECVERR, 1)
        own.setsockopt(socket.IPPROTO_IP, socket.IP_TTL, number)
        start = time.monotonic()
        own.sendto(b"devtools", (address, TRACE_PORT + number))
        while time.monotonic() < start + HOP_SECONDS:
            try:
                _, extra, _, _ = own.recvmsg(512, 512, socket.MSG_ERRQUEUE | socket.MSG_DONTWAIT)
            except BlockingIOError:
                time.sleep(0.002)
                continue
            duration = round((time.monotonic() - start) * 1000, 1)
            for level, kind, content in extra:
                if level == socket.IPPROTO_IP and kind == IP_RECVERR and len(content) >= ERROR.size:
                    _, _, reason, _, _, _, _, sender = ERROR.unpack_from(content)
                    return socket.inet_ntoa(sender), duration, reason == 3
    return "", None, False


def trace(address, pool):
    hops = []
    for number, (sender, duration, is_end) in enumerate(
        pool.map(lambda n: hop(address, n), range(1, MOST_HOPS + 1)), 1
    ):
        hops.append({"number": number, "address": sender, "ms": duration})
        if is_end or sender == address:
            break
    while hops and not hops[-1]["address"]:
        hops.pop()
    say(path={"hops": hops, "isWhole": bool(hops) and hops[-1]["address"] == address})


def look(options, pool):
    try:
        found = socket.getaddrinfo(options.name, None, type=socket.SOCK_STREAM)
    except OSError as error:
        look_up(options.name, pool)
        say(problem=error.strerror or str(error))
        return
    # A host with both versions of IP is looked at over IPv4, whose way can be followed.
    address = sorted((one[4][0] for one in found), key=lambda one: ":" in one)[0]
    say(address=address)
    is_name = options.name != address
    wanted = sorted({*PORTS, options.port} - {None})
    jobs = [pool.submit(owner, address)]
    if is_name:
        jobs.append(pool.submit(look_up, options.name, pool))
    if ":" not in address:
        jobs.append(pool.submit(trace, address, pool))
    ports = list(pool.map(lambda port: knock(address, port), wanted))
    say(ports=ports)
    is_open = [one["number"] for one in ports if one["isOpen"]]
    secure = next((port for port in (options.port, 443, 8443) if port in is_open and port not in (22, 80)), None)
    if secure:
        jobs.append(pool.submit(certificate, options.name, address, secure, options.trust))
    ping(address, next(iter(is_open), None))
    for job in jobs:
        try:
            job.result()
        except (OSError, ValueError, KeyError, AttributeError):
            continue  # that part has nothing to show


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("name")
    parser.add_argument("port", type=int, nargs="?")
    parser.add_argument("--trust")
    parser.add_argument("--compare", action="store_true")
    parser.add_argument("--owners", action="store_true", help="the name is a list of addresses between commas")
    options = parser.parse_args()
    # Enough for all hops at once, beside the rest.
    with concurrent.futures.ThreadPoolExecutor(MOST_HOPS + 16) as pool:
        if options.compare:
            compare(options.name, pool)
        elif options.owners:
            owners(options.name, pool)
        else:
            look(options, pool)


if __name__ == "__main__":
    # A thread that still waits for an answer does not hold up the end.
    main()
    os._exit(0)
