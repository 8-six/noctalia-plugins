# __TITLE__

Counts clicks in the bar and shows the total in a panel.

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/__NAME__` |
| Entries | Bar widget: `widget`; panel: `panel` |

## Usage

Add the `widget` in **Settings → Bar**. A left click counts and a right click opens the panel, as does:

```sh
noctalia msg panel-toggle 8-six/__NAME__:panel
```

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `show_count` | `bool` | `true` | Shows the number next to the icon. |
