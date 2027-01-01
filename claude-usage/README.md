# Claude usage

The limits of your Claude plans in the bar, and the tokens, cost and sessions of Claude Code for each account.

![The panel, with three accounts](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/claude-usage` |
| Entries | Bar widget: `status`; panel: `panel`; service: `service` |

## Requirements

- `claude`, which is Claude Code, logged in with a plan (Pro, Max, Team or Enterprise). It was tested with 2.1.358. A key of
  the API has no limits to show, only the use.
- `awk`, `cut`, `find`, `grep`, `head`, `sed`, `sh`, `tr` and `xargs`, which every distribution has.

## Usage

Add `status` in **Settings → Bar**. Under the pointer are the limits, and a click opens the panel, as does:

```sh
noctalia msg panel-toggle 8-six/claude-usage:panel
```

- **5h** and **7d** are the two limits of a plan: how much is used, and when they start again. From 90% on they are red.
  The line over the blocks is where an even use would be by now.
- Under the pointer, **7d** also has the weekly limits of single models and the extra usage, when the plan has them.
- **Today** and **7 days** are tokens without those read again from the cache, which are under the pointer.
- **Estimated** is what the tokens of today would cost through the API. A plan does not charge it. A `+` means that some
  model has no known price.
- **Lines** are those that Claude Code added and removed in files with its own tools.
- The number at the top of a card is how many sessions are open, with their folders under the pointer.

### Several accounts

Claude Code keeps one login per folder, so each account needs its own:

```sh
CLAUDE_CONFIG_DIR=~/.claude-work claude
```

Log in there once. The plugin finds `~/.claude` and the folders beside it with a name like `.claude-work`, also in
`~/.config`. To change the order or the names, or for other folders, list them in **Accounts**. Accounts that take turns
with `/login` in one folder share one card, which has the limits of the current login and the use of all.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `accounts` | `string_list` | `[]` | One folder per account, such as `Work = ~/.claude-work`. Without any, they are found. |
| `minutes` | `int` | `5` | How often everything is read, 1 to 60. An open panel reads every minute. |
| `color_five` | `color` | `primary` | The color of 5h. |
| `color_week` | `color` | `tertiary` | The color of 7d. |

Of the bar widget:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `design` | `select` | `stacked` | `side` by side, `stacked`, `joined`, `thin` (7d as a line), `marked` (7d as a mark), `pill` or `columns`. |
| `which` | `select` | `in_use` | The account where Claude Code answered last, `all`, or `one`. |
| `account` | `string` | | The name of that one, as in the panel. |
| `beside` | `select` | `none` | The `percent` of 5h, or the `time` until it starts again. |
| `pace` | `bool` | `false` | A mark where an even use would be by now. |
| `glyph` | `glyph` | `sparkles` | The icon. |

## IPC

```sh
noctalia msg plugin 8-six/claude-usage:service all refresh
```

## Notes

- The limits come from Claude Code itself, which is asked with `get_usage`, the request behind `/usage`. It costs no tokens.
  Anthropic marks that request as experimental, so an update of Claude Code may change it.
- The plugin never reads a token or a password. Claude Code uses its own login and is the only one that goes to the network.
- The use is added up from the transcripts in `projects/` of each folder. Nothing of what they say leaves the program that
  adds them, only numbers and names of models. What you do on other computers or on claude.ai counts for the limits only.
- The prices are in `lib/prices.luau`, with the page they are from.
