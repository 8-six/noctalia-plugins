#!/usr/bin/env python3
"""Bundles a Luau file and the modules it requires into one script on stdout.

The host resolves `require("./x.luau")`; the `luau` command line does not, so tests and benchmarks
are bundled first. `.tools/host_stub.luau` stands in for the host globals.
"""

import re
import sys
from pathlib import Path

REQUIRE = re.compile(r'require\("(\.\.?/[^"]+\.luau)"\)')
DIRECTIVE = re.compile(r"^--!\w+\n")


def main() -> None:
    entry = Path(sys.argv[1]).resolve()
    names: dict[Path, str] = {}
    modules: list[tuple[str, str]] = []

    def visit(path: Path) -> str:
        if path not in names:
            names[path] = f"__modules[{len(names) + 1}]"
            modules.append((names[path], load(path)))
        return names[path]

    def load(path: Path) -> str:
        source = DIRECTIVE.sub("", path.read_text(encoding="utf-8"))
        return REQUIRE.sub(lambda m: visit((path.parent / m[1]).resolve()), source)

    body = load(entry)
    print((Path(__file__).parent / "host_stub.luau").read_text(encoding="utf-8"))
    print("local __modules: any = {}")
    # `load` appends a module only after its own dependencies, so this order is safe to run.
    for name, source in modules:
        print(f"{name} = (function()\n{source}\nend)()")
    print(body)


main()
