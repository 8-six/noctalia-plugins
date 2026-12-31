"""Finds which answer brought something that a page shows, and where in it.

A page writes 199.90 as 199,90, and an API may have it as 19990 cents, so a number is looked for in every such form.
"""

import html
import json
import re

MOST_BODY = 5_000_000  # characters of one answer
MOST_PLACES = 3  # in one answer
MOST_TEXT = 200  # of what is shown
MOST_CHILDREN = 14
SPARE = {"br", "img", "input", "meta", "link", "hr", "source", "wbr", "area", "base", "col", "embed", "track"}
RANK = {"json": 0, "page": 1, "header": 2, "html": 3, "text": 4}
# The program that mitmproxy offers to download comes without html.parser.
TOKEN = re.compile(r"""<!--.*?-->|<(/?)([a-zA-Z][\w:-]*)((?:"[^"]*"|'[^']*'|[^'">])*)>|<![^>]*>""", re.DOTALL)
ATTRIBUTE = re.compile(r"""([^\s=/"'>]+)(?:\s*=\s*("[^"]*"|'[^']*'|[^\s"'>]+))?""")
RAW = {"script", "style"}
ASSIGNED = re.compile(r"(?:^|[;\s])(?:window\.)?([\w$.]+)\s*=\s*(?=[{\[])")


def forms_of(typed):
    """What to look for: as typed, and a number as programs write it."""
    typed = typed.strip()
    bare = re.sub(r"^[^\d-]*?(?=-?\d)|\s|%$", "", typed) if re.fullmatch(r"\D{0,4}-?[\d.,\s]+%?", typed) else ""
    if not re.search(r"\d", bare):
        return [typed], []
    decimal = re.fullmatch(r"(-?[\d.,]*?)[.,](\d{1,2})", bare)
    whole = re.sub(r"[.,]", "", decimal[1] if decimal else bare)
    if not re.fullmatch(r"-?\d+", whole):
        return [typed], []
    numbers = [float(f"{whole}.{decimal[2]}") if decimal else float(whole)]
    forms = [typed, bare]
    if decimal:
        cents = decimal[2].ljust(2, "0")
        numbers.append(float(whole + cents))
        forms += [
            f"{whole}.{decimal[2]}".rstrip("0").rstrip("."),
            f"{whole}.{decimal[2]}",
            f"{whole}.{cents}",
            f"{whole},{cents}",
            whole + cents,
        ]
    else:
        forms.append(whole)
    return list(dict.fromkeys(forms)), numbers


def pattern_of(forms):
    """A number must not be a part of a longer one."""
    parts = []
    for form in sorted(forms, key=len, reverse=True):
        part = re.escape(form)
        part = rf"(?<![\d.,]){part}" if form[0].isdigit() else part
        parts.append(rf"{part}(?!\d|[.,]\d)" if form[-1].isdigit() else part)
    return re.compile("|".join(parts), re.IGNORECASE)


def short(value):
    text = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)
    return text[:MOST_TEXT]


def step(path, key):
    if isinstance(key, int):
        return f"{path}[{key}]"
    if re.fullmatch(r"[A-Za-z_$][\w$]*", key):
        return f"{path}.{key}" if path else key
    return f"{path}[{json.dumps(key, ensure_ascii=False)}]"


def outline(parent, key):
    """The value among those beside it, with what is inside them left out."""

    def closed(value):
        if isinstance(value, (dict, list)):
            return "{…}" if isinstance(value, dict) else f"[… {len(value)}]"
        return short(value) if isinstance(value, str) else value

    if isinstance(parent, list):
        return json.dumps([closed(parent[key])], ensure_ascii=False), 0
    names = list(parent)
    first = max(0, min(names.index(key) - MOST_CHILDREN // 2, len(names) - MOST_CHILDREN))
    shown = names[first : first + MOST_CHILDREN]
    return json.dumps({name: closed(parent[name]) for name in shown}, ensure_ascii=False), shown.index(key)


class Search:
    def __init__(self, typed):
        self.forms, self.numbers = forms_of(typed)
        self.pattern = pattern_of(self.forms)

    def matches(self, value):
        if isinstance(value, bool) or value is None:
            return False
        if isinstance(value, (int, float)):
            return value in self.numbers
        return isinstance(value, str) and self.pattern.search(value) is not None

    def in_json(self, root, kind="json", prefix=""):
        """The nearest to the top come first."""
        places, level = [], [("", root)]
        while level and len(places) < MOST_PLACES:
            below = []
            for path, parent in level:
                for key, value in parent.items() if isinstance(parent, dict) else enumerate(parent):
                    if isinstance(value, (dict, list)):
                        below.append((step(path, key), value))
                    elif self.matches(value) and len(places) < MOST_PLACES:
                        around, position = outline(parent, key)
                        places.append(
                            {
                                "kind": kind,
                                "place": prefix + step(path, key),
                                "value": short(value),
                                "around": around,
                                "position": position,
                            }
                        )
            level = below
        return places

    def in_text(self, text, kind="text", place=""):
        places = []
        for found in self.pattern.finditer(text):
            start = max(text.rfind("\n", 0, found.start()) + 1, found.start() - MOST_TEXT // 2)
            line = text[start : start + MOST_TEXT].split("\n")[0].strip()
            number = text.count("\n", 0, found.start()) + 1
            places.append({"kind": kind, "place": place or f":{number}", "value": found[0], "around": line})
            if len(places) == MOST_PLACES:
                break
        return places

    def in_html(self, text):
        page = Page(self)
        page.read(text)
        return page.data + page.places[:MOST_PLACES]

    def in_headers(self, headers):
        places = []
        for name, value in headers.items(multi=True):
            if self.pattern.search(value):
                line = f"{name}: {short(value)}"
                places.append({"kind": "header", "place": name.lower(), "value": short(value), "around": line})
        return places[:MOST_PLACES]

    def in_answer(self, response):
        """The places in one answer, the easiest to read by a program first."""
        places = self.in_headers(response.headers)
        text = response.get_text(strict=False) if response.raw_content else None
        if text and "\0" not in text[:1024]:
            places += self.in_body(text[:MOST_BODY])
        return sorted(places, key=lambda place: RANK[place["kind"]])[:MOST_PLACES]

    def in_body(self, text):
        # A quick look saves the reading of all that cannot have it. JSON may write a letter as \u00e9.
        if not self.pattern.search(text) and "\\u" not in text:
            return []
        start = text.lstrip()[:1]
        if start in ("{", "["):
            try:
                return self.in_json(json.loads(text))
            except (ValueError, RecursionError):
                return self.in_text(text)
        return self.in_html(text) if start == "<" else self.in_text(text)


class Page:
    """Finds text and attributes with the way to them, and the data that a page carries in its scripts."""

    def __init__(self, search):
        self.search, self.open = search, []
        self.places, self.data = [], []

    def read(self, text):
        at = 0
        while token := TOKEN.search(text, at):
            self.read_text(text[at : token.start()])
            at = token.end()
            tag = (token[2] or "").lower()
            if token[1]:
                self.close(tag)
            elif tag:
                self.enter(tag, token[3])
            if tag in RAW and not token[1]:
                end = re.compile(f"</{tag}", re.IGNORECASE).search(text, at)
                stop = end.start() if end else len(text)
                if tag == "script":
                    self.read_script(text[at:stop])
                at = stop
        self.read_text(text[at:])

    def way(self):
        """From the last element with an id on, which is enough to select it."""
        names = [name for _, name in self.open]
        start = max((at for at, name in enumerate(names) if "#" in name), default=0)
        return " > ".join(names[max(start, len(names) - 4) :])

    def enter(self, tag, written):
        attributes = [(one[1], html.unescape((one[2] or "").strip("\"'"))) for one in ATTRIBUTE.finditer(written)]
        values = dict(attributes)
        classes = (values.get("class") or "").split()
        name = f"{tag}#{values['id']}" if values.get("id") else ".".join([tag, *classes[:1]])
        self.open.append((tag, name))
        for key, value in attributes:
            if value and self.search.pattern.search(value):
                around = f'<{tag} {key}="{short(value)}">'
                self.places.append(
                    {"kind": "html", "place": f"{self.way()}[{key}]", "value": short(value), "around": around}
                )
        if tag in SPARE:
            self.open.pop()

    def close(self, tag):
        for at in range(len(self.open) - 1, -1, -1):
            if self.open[at][0] == tag:
                del self.open[at:]
                break

    def read_text(self, data):
        if data and (found := self.search.pattern.search(data := html.unescape(data))):
            around = short(" ".join(data.split()))
            self.places.append({"kind": "html", "place": self.way(), "value": found[0], "around": around})

    def read_script(self, data):
        name = self.open[-1][1]
        decoder = json.JSONDecoder()
        starts = [(name, len(data) - len(data.lstrip()))] if data.lstrip()[:1] in ("{", "[") else []
        starts += [(found[1], found.end()) for found in ASSIGNED.finditer(data)] if not starts else []
        for start, at in starts:
            try:
                value, _ = decoder.raw_decode(data, at)
            except (ValueError, RecursionError):
                continue
            self.data += self.search.in_json(value, "page", f"{start} → ")
