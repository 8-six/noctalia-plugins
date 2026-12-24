# Naming

A name says what the thing holds or does at the place it is used, in whole words.

| What | Case | Example |
| --- | --- | --- |
| File | lowercase, one word or two run together | `columnchart.luau`, `timerange.luau` |
| Module table | `M` inside the file; the file's name where it is required | `local layout = require("../lib/layout.luau")` |
| Type | PascalCase | `Card`, `Options` |
| Function, variable, field, parameter | camelCase | `rowHeight`, `clampUnits` |
| Constant | UPPER_SNAKE_CASE | `MIN_UNITS` |
| Callback the host calls | the host's own name, global | `onOpen`, `update` |
| Setting key, translation key, IPC event | snake_case, dots between groups | `card_outline`, `settings.legend.label` |

- **A function that returns a value is a noun or a question** (`seriesColors(name)`), and one that acts is a verb
  (`add`, `draw`). No `get` prefix.
- **A boolean reads as a yes or no**: `isWide`, `hasOutline`, `fillsRows`. Never a negative.
- **A list is plural** (`cards`), a map is `<value>By<Key>` when both sides matter (`cardById`), a count is
  `cardCount`.
- **The unit goes in the name** when the type cannot carry it: `timeoutMs`, `refreshSeconds`.
- **Acronyms are words**: `parseUrl`, `cardId`.
- **The module is part of the name**: `layout.rows`, not `layout.layoutRows`.
- **The same thing has the same name everywhere.** Look for the word the code already uses before you pick one.
- Short idiomatic names are fine in a small scope: `i`, `k`, `v`, `ok`, `err`, `fn`, `dt`. Elsewhere, a word.
- A name that shadows another is an error in selene. Rename the inner one by what it holds. A module whose name you
  also want for a variable takes a plural or a longer local: `local cards = require("../lib/card.luau")`.
- Fields that mirror Grafana's JSON or the host's props keep their names.
