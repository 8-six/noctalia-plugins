# Layout

Every file is laid out in the same order, so a reader knows where to look.

## Folders of a plugin

```
plugin.toml        manifest
widget.luau …      entry scripts, one per entry, thin
lib/               logic with no drawing and no I/O; what the tests cover
ui/                drawing that any entry can use
panel/, service/   the parts of one entry, when it is too big for one file
tests/             *_test.luau, one per module of lib/
translations/      en.json is the source
```

`lib/` requires only `lib/`. `ui/` may require `lib/`. An entry's folder may require both, and never another entry's.

## File

| # | Section | Notes |
| --- | --- | --- |
| 1 | `--!strict`, then one to three comment lines | what the file is for and what it leaves out |
| 2 | `require` lines | one block, sorted by `just fmt`, none unused; a third-party library would open a second block. The path is a literal, so the checker can follow it |
| 3 | Types | `type Card = types.Card` first, then this file's, exported ones before private ones |
| 4 | Constants | one that only one function uses still stays here |
| 5 | `local M = {}` | with the constants other modules read: `{ UNITS = UNITS }` |
| 6 | Module state | only what is strictly needed, such as a weak cache |
| 7 | Functions | each private helper just above its first caller, since a `local` must exist before its use |
| 8 | `return table.freeze(M)` | a named table, so searching for `M.rows` finds it |

- **Requiring a module does nothing else** [gochecknoinits]: no I/O, request, process, timer, watch or heavy work.
  Expose `new`, `start` or `init`, and let the entry script call it.
- **An entry script is thin.** It requires, starts its part, and defines the callbacks the host calls, which delegate.
- **Split a file** when a reader looks for two things in it separately, not at a line count.
- **A module is about one thing**, with a name that says which. A helper used by one module lives in it.

## Function

Parameters: the subject, then the inputs, then the options, then the callback. When a call no
longer reads without looking up the names, they become a record. The body is guards, then steps, then one `return`.
