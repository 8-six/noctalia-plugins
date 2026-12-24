# Checks

`just check` is what CI runs, and `just --list` names its parts.

| Limit | Value | Checked by |
| --- | --- | --- |
| Line length [lll] | 120 columns | `check_limits.py` |
| Cyclomatic complexity [cyclop] | 12 | selene |
| Cognitive complexity [gocognit] | 14 | `check_limits.py` |
| Nested `if` [nestif] | 3 | `check_limits.py` |
| Raw size or color in a style prop, a copy of a default, a corner scaled twice, a control without `controlSize` | none; see the [tokens](../../noctalia-plugins/references/tokens.md) | `check_limits.py` |
| Function length [funlen] | 60 lines, 40 statements | `check_limits.py` |

- **dprint** decides the format, with the stylua plugin for Luau, and sorts the `require` block. Change the code, never the format around it.
- **selene** knows the host's globals from [`noctalia.yml`](../../../../noctalia.yml). A new `on…` callback needs
  nothing; a new host namespace goes there.
- **luau-lsp** knows the host's types from [`noctalia.d.luau`](../../../../noctalia.d.luau). When a newer Noctalia
  adds a prop, add it there with its API level and mark it "local".
- **check_translations.py** compares the languages with `en.json` and with the keys the code names. A key built from
  parts keeps its fixed part first, `` `settings.{key}.label` ``, so that the script can match it.

A finding is a reason to change the code. Suppress one only when the rule is wrong about this line, with the reason
beside it. When a tool is missing, say which checks you could not run.
