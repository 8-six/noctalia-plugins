#!/usr/bin/env python3
"""Enforces the limits of the luau-style skill that selene, stylua and luau-lsp do not cover.

Works on the syntax tree from `luau-ast`: function length and statements, cognitive complexity, nested
ifs, discarded returns, forbidden calls, line length, blank lines around blocks, and sizes and colors that
do not follow the shell (see the tokens reference of the noctalia-plugins skill).

Usage: check_limits.py [--fix] FILE...    --fix inserts the missing blank lines.
"""

import json
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

MAX_LINE = 120
MAX_LINES = 60
MAX_STATEMENTS = 40
MAX_COGNITIVE = 14
MAX_NESTED_IF = 3
FORBIDDEN = {"loadstring", "load", "getfenv", "setfenv"}
# Sizes come from the shell's tokens, so that the plugin changes with the shell.
TOKEN_FILE = "tokens.luau"
RAW_SIZE = re.compile(
    r"\b(radius|gap|padding[HV]?|fontSize|borderWidth|thickness|spacing) = [1-9][\d.]*(?![\d.]| \*)"
    r"|ui\.glyph\(\{.*\bsize = [1-9]"
)
RAW_COLOR = re.compile(r"\b(fill|color|border|track|markerColor) = \"#")
HOST_DEFAULT = re.compile(r"\bborderWidth = (1|style\.LINE)\b|ui\.(label|glyph)\(\{.*\bcolor = \"on_surface\"")
SIZED_CONTROLS = {"ui.button", "ui.select", "ui.input", "ui.slider"}
TEST_FILE = re.compile(r"(_test|\.spec|_bench)\.luau$")
SUPPRESSION = re.compile(r"--!nocheck|--!nonstrict|selene: allow\([^)]*\)\s*$|\bTODO\s*$")

BLOCKS = {
    "AstStatIf",
    "AstStatFor",
    "AstStatForIn",
    "AstStatWhile",
    "AstStatRepeat",
    "AstStatBlock",
    "AstStatFunction",
    "AstStatLocalFunction",
}
LOOPS = {"AstStatFor", "AstStatForIn", "AstStatWhile", "AstStatRepeat"}


def children(node):
    values = node.values() if isinstance(node, dict) else node
    for value in values:
        if isinstance(value, (dict, list)):
            yield value


def kind(node):
    return node.get("type") if isinstance(node, dict) else None


def line_of(node):
    return int(node["location"].split(",")[0]) + 1


def end_line_of(node):
    return int(node["location"].split(" - ")[1].split(",")[0]) + 1


def statements(node):
    """Statements in a function, not counting blocks or nested functions."""
    total = 0
    for child in children(node):
        if kind(child) == "AstExprFunction":
            continue
        name = kind(child) or ""
        total += name.startswith("AstStat") and name != "AstStatBlock"
        total += statements(child)
    return total


def boolean_runs(node, parent=None):
    """One point per run of the same and/or operator."""
    total = 0
    here = parent
    if kind(node) == "AstExprBinary" and node["op"] in ("And", "Or"):
        here = node["op"]
        total += here != parent
    for child in children(node):
        if kind(child) == "AstExprFunction" or (kind(child) or "").startswith("AstStat"):
            continue
        total += boolean_runs(child, here)
    return total


def cognitive(node, depth=0):
    """Cognitive complexity: nesting costs more than sequence, and else-if chains stay flat."""
    name = kind(node)
    if name == "AstStatIf":
        total = 1 + depth + boolean_runs(node["condition"]) + cognitive(node["thenbody"], depth + 1)
        rest = node.get("elsebody")
        while kind(rest) == "AstStatIf":
            total += 1 + boolean_runs(rest["condition"]) + cognitive(rest["thenbody"], depth + 1)
            rest = rest.get("elsebody")
        return total + (1 + cognitive(rest, depth + 1) if rest else 0)

    if name in LOOPS:
        return 1 + depth + sum(cognitive(child, depth + 1) for child in children(node))
    if name == "AstExprFunction":
        return 0  # Measured on its own.
    own = boolean_runs(node) if name in {"AstStatLocal", "AstStatAssign", "AstStatReturn", "AstStatExpr"} else 0
    return own + sum(cognitive(child, depth) for child in children(node))


def nested_ifs(node, depth=0):
    if kind(node) == "AstExprFunction":
        return 0
    if kind(node) == "AstStatIf":
        deepest = max(depth + 1, nested_ifs(node["thenbody"], depth + 1))
        rest = node.get("elsebody")
        if rest:
            deepest = max(deepest, nested_ifs(rest, depth if kind(rest) == "AstStatIf" else depth + 1))
        return deepest
    return max((nested_ifs(child, depth) for child in children(node)), default=0)


def check_function(function, is_test):
    body = function["body"]
    length = end_line_of(function) - line_of(function) + 1
    count = statements(body)
    if not is_test:
        if length > MAX_LINES:
            yield f"function is {length} lines long (max {MAX_LINES})"
        if count > MAX_STATEMENTS:
            yield f"function has {count} statements (max {MAX_STATEMENTS})"
    if (score := cognitive(body)) > MAX_COGNITIVE:
        yield f"cognitive complexity is {score} (max {MAX_COGNITIVE})"
    if (depth := nested_ifs(body)) > MAX_NESTED_IF:
        yield f"ifs are nested {depth} deep (max {MAX_NESTED_IF})"


def has_function(node):
    return any(kind(child) == "AstExprFunction" or has_function(child) for child in children(node))


def is_block(node):
    """A statement that needs breathing room: a block or callback longer than two lines."""
    if end_line_of(node) - line_of(node) < 2:
        return False
    return kind(node) in BLOCKS or has_function(node)


def missing_blanks(node, lines):
    """Line numbers that need a blank line after them."""
    if kind(node) == "AstStatBlock":
        body = node["body"]
        for before, after in zip(body, body[1:]):
            is_return = kind(after) == "AstStatReturn"
            is_guard = len(body) == 2 and not is_block(before) and not is_block(after)
            if not (is_block(before) or is_block(after) or (is_return and not is_guard)):
                continue
            between = lines[end_line_of(before) : line_of(after) - 1]
            if all(line.strip() for line in between):
                yield end_line_of(before)
    for child in children(node):
        yield from missing_blanks(child, lines)


def called_name(call):
    target = call["func"]
    if kind(target) == "AstExprGlobal":
        return target["global"]
    if kind(target) == "AstExprIndexName" and kind(target["expr"]) == "AstExprGlobal":
        return f"{target['expr']['global']}.{target['index']}"
    return ""


def check_tree(node, is_test):
    name = kind(node)
    if name == "AstExprFunction":
        for problem in check_function(node, is_test):
            yield line_of(node), problem
    elif name == "AstExprCall" and called_name(node) in FORBIDDEN | {"os.execute", "io.popen"}:
        yield line_of(node), f"{called_name(node)} is forbidden"
    elif name == "AstExprCall":
        for problem in check_control(node):
            yield line_of(node), problem
    elif name == "AstStatLocal" and sum(v["name"] == "_" for v in node["vars"]) > 2:
        yield line_of(node), "too many discarded returns; return a table instead"
    for child in children(node):
        yield from check_tree(child, is_test)


def literal_props(call):
    """The props written out in a `ui.*` call, or None when they come from somewhere else."""
    first = call["args"][0] if call["args"] else None
    if kind(first) != "AstExprTable":
        return None
    items = {}
    for item in first["items"]:
        if item["kind"] != "record":
            return None
        items[item["key"]["value"]] = item["value"]
    return items


def check_control(call):
    """What the host does with a prop depends on the control."""
    name = called_name(call)
    if not name.startswith("ui."):
        return
    props = literal_props(call)
    if props is None:
        return
    if name in SIZED_CONTROLS and not {"controlSize", "height"} & props.keys():
        yield "without a controlSize its height ignores the UI scale"
    radius = props.get("radius")
    if name == "ui.dropZone" and kind(radius) == "AstExprCall":
        yield "the host scales this radius itself; pass the plain token"
    if name == "ui.progress" and radius is not None:
        yield "leave the radius out; the host has its own"


def raw_sizes(path, lines):
    """Lines that give a style prop a number, a hex color or the host's own default."""
    if TEST_FILE.search(path) or path.endswith(TOKEN_FILE):
        return
    for number, line in enumerate(lines, 1):
        if not line.lstrip().startswith("--") and RAW_SIZE.search(line):
            yield number, "raw size; use a token or work it out from one"
        if RAW_COLOR.search(line):
            yield number, "raw color; use a role such as primary or on_surface/0.6"
        if HOST_DEFAULT.search(line):
            yield number, "this is the host's default; leave the prop out"


def parse(path):
    result = subprocess.run(["luau-ast", path], capture_output=True, text=True, errors="replace", check=False)
    if result.returncode != 0:
        raise SyntaxError(result.stderr.strip() or result.stdout.strip()[:200])
    return json.loads(result.stdout)["root"]


def fix_file(path):
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    for number in sorted(set(missing_blanks(parse(path), lines)), reverse=True):
        lines.insert(number, "")
    Path(path).write_text("\n".join(lines) + "\n", encoding="utf-8")


def check_file(path):
    problems = []
    text = Path(path).read_text(encoding="utf-8")
    lines = text.splitlines()
    if not lines or lines[0] != "--!strict":
        problems.append((1, "the first line must be --!strict"))
    for number, line in enumerate(lines, 1):
        if len(line) > MAX_LINE:
            problems.append((number, f"line is {len(line)} characters long (max {MAX_LINE})"))
        if SUPPRESSION.search(line):
            problems.append((number, "suppression or TODO without a reason"))

    try:
        root = parse(path)
    except SyntaxError as error:
        return path, [(1, f"does not parse: {error}")]
    problems += raw_sizes(path, lines)
    problems += check_tree(root, bool(TEST_FILE.search(path)))
    problems += [(number, "add a blank line after this line") for number in missing_blanks(root, lines)]
    return path, sorted(problems)


def main():
    sys.setrecursionlimit(20000)
    paths = [path for path in sys.argv[1:] if path != "--fix"]
    failed = False
    if "--fix" in sys.argv:
        for path in paths:
            fix_file(path)
    with ThreadPoolExecutor() as pool:
        for path, problems in pool.map(check_file, paths):
            for number, problem in problems:
                failed = True
                print(f"{path}:{number}: {problem}")
    sys.exit(failed)


if __name__ == "__main__":
    main()
