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

- Headphones paired over Bluetooth, with BlueZ.
- `bash`, `gzip`, `sed`, `sha256sum` and `sort`, which every distribution has.
- Only on a processor other than x86-64: `go`, version 1.27 or newer. See [how to install it](https://go.dev/dl/).

The panel offers to install `headphonesd`, the program in [`headphonesd/`](headphonesd/) that talks to the headphones.
**Install** unpacks the one in [`prebuilt/`](prebuilt/), built from that source with `just prebuild`, and downloads
nothing. When you change the source, or on another processor, it builds the source with your Go. A `headphonesd` in the
`PATH` of Noctalia is used instead, if there is one.

## Usage

Add `status` in **Settings → Bar**. It shows the mode of noise control and the charge of the emptiest side, and hides
while no headphones are connected. Without `headphonesd` it stays with a download mark, and leads to the panel that
installs it. A middle click goes from cancelling to transparency to normal. Click it for the
panel, or run:

```sh
noctalia msg panel-toggle 8-six/headphones:panel
```

- **Equalizer** has the presets and a curve with a point for each band. Moving one starts your own curve.
- **LDAC**, **Two devices** and **Spatial sound** restart the headphones, so the panel asks first. LDAC and two devices
  do not work together.
- **Buttons**, or **Touches** on the earbuds, sets what each one does.
- **Settings** has the balance, the voice prompts, the timers and the diagnostics to copy into a report.
- The button with a phone releases the controls, since the headphones answer to one app at a time. The sound stays. They
  come back when the headphones connect again, or with **Take them back**.

Alt+Left goes back from a page.

What a model does not have is not in its panel.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `low_battery` | `int` | `20` | Charge, in percent, at which a side sends a notification and turns red. `0` turns it off. |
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
- The headphones do not say the curve of a preset, so the points rest at zero while one is on.
- The service runs `headphonesd run` while the plugin is on, and `headphonesd send` for each change. They only use
  Bluetooth, through the system D-Bus, and save nothing.
- `install.sh` runs when you press **Install**, and again when an update of the plugin changes the source. The program
  is in the data directory of the plugin. When that fails, the one that is there goes on.
