# Headphones

Controls the QCY H3 Pro and the SOUNDPEATS Capsule3 Pro+ from your shell: noise cancelling, equalizer, buttons and
battery, without the app on the phone.

![The equalizer, the panel of the H3 Pro and the panel of the Capsule3 Pro+](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/headphones` |
| Entries | Bar widget: `status`; panel: `panel`; service: `service` |

## Requirements

- Headphones paired over Bluetooth, with BlueZ: the plugin uses its `bluetoothctl`, and `gdbus` of GLib.
- `env`, `grep`, `mkfifo`, `mktemp` and `sh`, which every distribution has.
- Optional: `socat`. With it a QCY H3 Pro is reached over the connection that carries the sound. Without it, or when
  that fails, the plugin uses Bluetooth LE, as it does for the Capsule3 Pro+.

There is nothing to build, install or download. The panel names a tool that is missing.

## Usage

Add `status` in **Settings → Bar**. It shows the mode of noise control and the charge of the emptiest side, and hides
while no headphones are connected. It stays, with a warning, while a tool is missing. A middle click goes from cancelling
to transparency to normal. Click it for the panel, or run:

```sh
noctalia msg panel-toggle 8-six/headphones:panel
```

- The block at the top has the noise control, with its scene and strength on a model that has them.
- **Equalizer** has a slider for each band and the presets. Moving a band starts your own curve.
- **LDAC**, **Two devices** and **Spatial sound** restart the headphones, so the panel asks first. LDAC and two devices
  do not work together.
- **Buttons**, or **Touches** on the earbuds, sets what each one does.
- **Settings**, the gear, has the balance, the voice prompts, the timers and the diagnostics to copy into a report.
- The button with a phone releases the controls, since the headphones answer to one app at a time. The sound stays. They
  come back when the headphones connect again, or with **Take them back**.

A change shows at once. If the headphones do not take it, the panel says so and shows what they have. Alt+Left goes back from a page.

What a model does not have is not in its panel.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `low_battery` | `int` | `20` | Charge, in percent, at which a side sends a notification and turns red. `0` turns it off. |
| `main_block` | `select` | `filled` | How the noise control stands out while it is on: `filled` with the main color, or `quiet`, with an outline. |
| `meter` | `select` | `blocks` | How the panel and the bar show the charge: `blocks`, `bars` or `ticks`. |
| `colors` | `select` | `single` | `single` uses the main color, `sides` has one per side, `neutral` has none. A low battery is red in all. |
| `show_battery` | `bool` | `true` | Of the bar widget: shows the charge next to the icon. |
| `design` | `select` | `cell` | Of the bar widget: `cell` is a battery with the number inside, `blocks` follows `meter`, `tubes` is a tube, `underline` a bar under the icon, `number` only the number. |
| `show_number` | `bool` | `true` | Of the bar widget: shows the charge in percent, in the battery or after the drawing. |

## IPC

```sh
noctalia msg plugin 8-six/headphones:service all noise next    # or anc, transparency, off
noctalia msg plugin 8-six/headphones:service all release
noctalia msg plugin 8-six/headphones:service all resume
```

## Notes

- Nobody has confirmed the protocol of the Capsule3 Pro+ on a real pair yet.
- The H3 Pro does not say the curve of a preset, so its bands rest in the middle while one is on.
- The service is all Luau. It keeps one `gdbus monitor`, and one `bluetoothctl` or `socat` for each pair whose controls it
  holds. While they are connected it reads them again every two minutes, for what they do not announce. It uses no
  network, and saves nothing.
