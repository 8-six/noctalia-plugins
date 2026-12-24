# Tests

`just test <plugin>` runs every `<plugin>/tests/*_test.luau` with the `luau` command line, outside Noctalia.
[`.tools/host_stub.luau`](../../../../.tools/host_stub.luau) stands in for the few host functions that `lib/` uses.

- Test the modules in `lib/`, through what they export. What a plugin draws is judged by looking at it, with the
  [`noctalia-plugins`](../../noctalia-plugins/SKILL.md) skill.
- `check(name, got, want)` from [`.tools/testing.luau`](../../../../.tools/testing.luau) compares by structure. Every
  file ends with `testing.finish()`: without it, a failure does not fail the run.
- The name states what a user relies on: `"a card alone keeps its width"`.
- Set up, act, check, each a breathing step. A small builder (`card("a", { span = 2 })`) shows only what matters to
  the case.
- A bug gets a test that failed before the fix.

A test fails when, and only when, a behavior breaks. Rewrite one that recomputes the expected value with the code's
own logic, compares a constant with itself, or passes whatever the code does. The expected value is a literal you
worked out by hand.

Tests follow every rule of this skill except the ones on copied blocks, repeated literals, length and doing one job
[dupl, goconst, funlen, maintidx].
