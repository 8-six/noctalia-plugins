"""JA4: how a client says hello in TLS, in the short form that sites compare.

https://github.com/FoxIO-LLC/ja4/blob/main/technical_details/JA4.md
"""

import hashlib

SERVER_NAME, SIGNATURES, PROTOCOLS, VERSIONS = 0x0000, 0x000D, 0x0010, 0x002B
NAMES = {0x0304: "13", 0x0303: "12", 0x0302: "11", 0x0301: "10"}


def is_grease(number):
    """The made-up numbers that browsers mix in."""
    return number & 0x0F0F == 0x0A0A and number >> 8 == number & 0xFF


def numbers(data):
    return [int.from_bytes(data[at : at + 2], "big") for at in range(0, len(data) - 1, 2)]


def digest(words):
    return hashlib.sha256(words.encode()).hexdigest()[:12] if words else "0" * 12


def listed(values):
    return ",".join(f"{value:04x}" for value in values)


def ja4(ciphers, extensions, protocols):
    """`extensions` has the number and the content of each, and `protocols` the names in the order of the client."""
    ciphers = [cipher for cipher in ciphers if not is_grease(cipher)]
    content = {number: data for number, data in extensions if not is_grease(number)}
    versions = [version for version in numbers(content.get(VERSIONS, b"")[1:]) if not is_grease(version)]
    first = protocols[0].decode("latin-1") if protocols else ""
    start = "".join(
        [
            "t",
            NAMES.get(max(versions, default=0x0303), "00"),
            "d" if SERVER_NAME in content else "i",
            f"{min(len(ciphers), 99):02}{min(len(content), 99):02}",
            first[0] + first[-1] if first else "00",
        ]
    )
    named = listed(sorted(number for number in content if number not in (SERVER_NAME, PROTOCOLS)))
    signatures = listed(one for one in numbers(content.get(SIGNATURES, b"")[2:]) if not is_grease(one))
    return "_".join([start, digest(listed(sorted(ciphers))), digest(f"{named}_{signatures}" if signatures else named)])
