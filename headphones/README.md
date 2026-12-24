# Headphones

Controls the QCY H3 Pro and the SOUNDPEATS Capsule3 Pro+ from your shell: noise cancelling, equalizer, buttons and
battery, without the app on the phone.

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/headphones` |
| Entries | Bar widget: `status`; panel: `panel`; service: `service` |

## Requirements

- Headphones paired over Bluetooth, with BlueZ.
- `bash`, `curl`, `sha256sum` and `tar`, which most systems have.

The panel offers to install `headphonesd`, the program in [`headphonesd/`](headphonesd/) that talks to the headphones.
**Install** builds it from the source that comes with the plugin. If there is no Go that can do it, Go is downloaded
from `go.dev` (70 MB), checked against its checksum, and removed at the end. A `headphonesd` in the `PATH` of Noctalia is
used instead, if there is one.

## Usage

Add `status` in **Settings → Bar**. It shows the mode of noise control and the charge of the emptiest side, and hides
while no headphones are connected. A middle click goes from cancelling to transparency to normal. Click it for the
panel, or run:

```sh
noctalia msg panel-toggle 8-six/headphones:panel
```

- **Equalizer** has the presets and a bar for each band. Moving one starts your own curve.
- **LDAC**, **Two devices** and **Spatial sound** restart the headphones, so the panel asks first. LDAC and two devices do
  not work together.
- **Buttons**, or **Touches** on the earbuds, sets what each one does.
- The gear has the balance, the voice prompts, the timers and the diagnostics to copy into a report.
- The button with a phone releases the controls, since the headphones answer to one app at a time. The sound stays. They
  come back when the headphones connect again, or with **Take them back**.

What a model does not have is not in its panel.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `low_battery` | `int` | `20` | Charge, in percent, at which a side sends a notification and turns red. `0` turns it off. |
| `show_battery` | `bool` | `true` | Of the bar widget: shows the charge next to the icon. |

## IPC

```sh
noctalia msg plugin 8-six/headphones:service all noise next    # or anc, transparency, off
noctalia msg plugin 8-six/headphones:service all release
noctalia msg plugin 8-six/headphones:service all resume
```

## Notes

- Nobody has confirmed the protocol of the Capsule3 Pro+ on a real pair yet.
- The headphones do not say the curve of a preset, so the bars rest at zero while one is on.
- The service runs `headphonesd run` while the plugin is on, and `headphonesd send` for each change. They only use
  Bluetooth, through the system D-Bus, and save nothing.
- `install.sh` runs when you press **Install**, and again when an update of the plugin changes the source. The program is
  in the data directory of the plugin. Without a connection, the one that is there goes on.
