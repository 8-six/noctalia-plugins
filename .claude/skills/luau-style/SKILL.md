---
name: luau-style
description: Luau code style and layout for this repo (strict Luau in Noctalia's sandbox). Use when writing, editing or reviewing any .luau file, or when a check from selene, luau-lsp or check_limits.py fails.
---

Sources: the [Luau reference](https://luau.org/), Kampfkarren's [Luau
guidelines](https://github.com/Kampfkarren/kampfkarren-luau-guidelines) (their Roblox and React parts do not apply
here), and golangci-lint v2 with every linter on, whose names stand in brackets beside the rules that come from it. A
rule without a source is a choice made for this repo.

What the host offers, limits and forgets is in the [`noctalia-plugins`](../noctalia-plugins/SKILL.md) skill.

## Steps

1. Read the references every change needs: [`naming.md`](references/naming.md), [`layout.md`](references/layout.md)
   and [`comments.md`](references/comments.md). Then read the ones your change touches:
   - **Tests** (`*_test.luau`, or a module under `lib/`): [`testing.md`](references/testing.md).
   - **Checks** (a limit, a lint, a suppression, a tool's settings): [`tooling.md`](references/tooling.md).
2. Write the change by those rules and the core rules below.
3. Run `just fmt`, then `just check`. Done when it exits 0.
4. Reread each changed function as a reviewer would: every name a word, every member in its layout slot, every step
   breathing, every comment true for the code under it, every failure handled, no line tautological.

## Code must breathe

A function reads as **steps**, and a blank line separates two steps. A step is one value with its check, or one run of
calls that do a single thing together.

**Keep together**: a value and the short guard that checks it when nothing else follows, a run of `local` lines that
read one thing, a body of one or two statements.

**Separate** with a blank line: before `return`, before a block of more than two lines, and after any block that more
code follows. Never open a block with a blank line. `just fmt` adds the lines that `check_limits.py` can place by
itself.

```luau
function M.find(cards: { Card }, wanted: string): Card?
  if wanted == "" then
    return nil
  end

  for _, card in cards do
    if card.id == wanted or card.title == wanted then
      return card
    end
  end

  return nil
end
```

- **Guard first.** Return early when the function has nothing left to do, so the main path runs at the lowest indent.
  When steps are independent of each other, give each its own `if` instead: an early `return` there would skip the
  next one.
- Split a function because it has two jobs, such as parsing and I/O [maintidx], not to get under a number.

## Types

The type checker is the first test. Write code whose mistakes it can see.

- Every file starts with `--!strict`. Every parameter, return and record is typed, private functions included. A local
  gets a type only when inference needs it: an empty table, a widened union.
- **A closed set of strings is a union**: `type Fill = "none" | "single" | "all"`. The last branch of a match proves
  that nothing is missing, because the checker rejects the call when a case is left over [exhaustive]:

  ```luau
  local function unreachable(value: never): never
    error(`unhandled case: {tostring(value)}`)
  end
  ```

- **A map read with a key that may be missing is `{ [string]: V? }`.** With `{ [string]: V }` the checker says every
  key is there, and `totals[name] + 1` fails in front of the user.
- An optional parameter keeps its `?` at the end of the whole type: `(string | () -> string)?`.
- **What comes from outside is `unknown` or `any` for one step only**: JSON, settings, `noctalia.state`, IPC, callback
  arguments. Check it with `type(...)` and hand on a typed record. A `::` cast follows such a check or a comment that
  says why it is safe.
- Records are plain tables and functions that take them: `layout.rows(cards, options)`. The only metatable here is `{
  __mode = "k" }`, for a cache that must not keep its keys alive.

## Idioms

- Conditional values use the `if` expression: `if isWide then 12 else 6`. `a and b or c` gives `c` whenever `b` is
  `nil` or `false`. Plain `x or default` is right for a default, unless `x` can be `false`.
- Ask about absence with `== nil` and `~= nil` when the value can be `false`, or when absence is the point of the
  branch. Bare truthiness is for booleans.
- Iterate with `for key, value in items do`. A list has no holes: `#` can answer either side of one, and the list does
  not cross `noctalia.json` or `noctalia.state` intact.
- Call builtins by their full name (`table.insert`, `math.max`), so a reader knows they are builtins.
- Build text with backticks: `` `{count} cards` ``.
- **Copy on write, shallowly**: `table.clone` the record you change and the path to it. Whatever is a cache key,
  crossed a callback or belongs to another module is read-only.
- A function either changes its argument and returns nothing, or returns a new value and leaves the argument alone.
- A function that can answer "none" ends in `return nil`. Return the same number of values from every branch, and a
  record rather than three results [dogsled].
- `table.create(n)` when the size is known. Work that runs per frame or per sample avoids tables and closures;
  elsewhere, the readable version wins until a measurement says otherwise.
- Name a number that carries meaning, and a literal used three times or more [goconst]. `0`, `1`, `-1`, a trivial
  index and an API's self-evident flag stay bare.
- Everything is `local`. The only globals are the callbacks the host calls.

## Errors

- Every `pcall`, `xpcall` and `(value, err)` is looked at. The method form gets a closure: `pcall(function()
  client:send() end)`.
- A failure that can happen (network, file, input) is a **value**: a `Response` with a kind, or `nil, err`. Never
  `nil, nil` [nilerr]. `error` and `assert` are for a bug in this code, because the host stops an entry that keeps
  raising.
- `assert` always has a message, and a constant one: Luau builds the text on every call, also when nothing fails. For
  a message with values, use `if ... then error(...)`.
- Data left out is said, in the log or on screen: a shortened list shows how many more there are.
- What you take, you release on the error path too: watches, timers, streams, frame ticks.

## No tautology

Every line does or proves something the code around it does not already.

- **Code**: no wrapper that forwards its arguments, no variable that is only returned on the next line, no check of
  what the type already proves, no copied block that holds logic [dupl].
- **Exports**: only what another module uses [interfacebloat].
- **Tests and comments**: see [`testing.md`](references/testing.md) and [`comments.md`](references/comments.md).

## Not enforced

Unused `self`, filling every field of a record, named returns, wrapping every error [wrapcheck], constants for an
obvious literal used once, a limit on public types, dependency allowlists [depguard], tests in another package
[testpackage] and [paralleltest].
