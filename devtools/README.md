# Devtools

See what a browser asks for, from your shell. It opens clean browsers whose traffic goes through
[mitmproxy](https://mitmproxy.org), and has an HTTP client that can send a request as a browser would.

![The capture of a shop, with a request open under the table](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/devtools` |
| Entries | Bar widget: `status`; panels: `panel`, `pinned`; service: `service` |

## Requirements

`curl` is needed. Each other tool serves one part, and the rest works without it:

| Tool | For | From the system | Container | Download |
| --- | --- | --- | --- | --- |
| [mitmproxy](https://mitmproxy.org) 12 | Capturing | yes | yes | yes, about 100 MB |
| [curl-impersonate](https://github.com/lexiforest/curl-impersonate) | Sending as a browser | yes | yes | yes |
| `certutil`, of NSS | Capturing Firefox and its relatives | yes | yes | no |
| [Camoufox](https://github.com/daijro/camoufox) | A Firefox against fingerprinting | yes | no | yes, some hundreds of megabytes |
| Chromium, Chrome, Firefox and others | Browsing | yes, or Flatpak | no | no |

The plugin takes the one of the system first, then a container in Podman or Docker, then a download. **Tools** changes that, or
takes the path of a program that you have elsewhere. A download is checked against its hash, stays in the data folder of
the plugin, and has a button that removes it.

## Usage

Add `status` in **Settings → Bar**. The icon has the color of the theme while something is captured or open. A click opens
the panel, as does the command, which also takes the name of a page: `capture`, `browsers`, `requests` or `tools`.

```sh
noctalia msg panel-toggle 8-six/devtools:panel browsers
```

- **Browsers** opens a clean browser with a click, captured or direct. When it closes, the plugin asks whether to keep its
  profile. One that was cut off, by a restart for example, is still there to continue. **Other** takes any program with your
  own flags, a proxy and a language.
- **Terminal** opens a terminal whose programs are captured.
- **Capture** lists the requests as they happen. A click shows the headers, the body and where the time went. **Repeat**
  takes the request to the HTTP client, and **Copy** gives it as curl, Python or Go. The pin keeps the list open beside the
  browser, **mitmweb** opens the page of mitmproxy, and the disk saves a HAR file.
- **Requests** keeps requests in folders, with variables such as `{{base}}`. A request can go out as a browser, and with the
  cookies of a profile. It can go out up to 200 times to measure how long the answers take and when the limit comes. The
  clipboard or a file brings in a curl command, a HAR file, or an OpenAPI document in JSON.

What it cannot do:

- An application that accepts only its own certificate cannot be read.
- A captured site sees the TLS fingerprint of mitmproxy, not the one of the browser. Open the browser direct where that
  matters.
- A proxy of the kind SOCKS works without a capture only.
- It shows the last 2000 requests.

## Permissions

The plugin runs as you and never asks for an administrator. It listens on `127.0.0.1` only. While the capture is on, other
users of this computer can reach those ports.

The certificate of mitmproxy is made on this computer. Only the profiles that the plugin opens and its terminal trust it,
never the system. Chromium gets the hash of its key as an argument, and Firefox gets a certificate store in the profile.

The plugin reaches the network for these:

| When | Where |
| --- | --- |
| The panel is open | The address service of the settings, at most every ten minutes |
| You download a tool | `downloads.mitmproxy.org`, or the releases on GitHub |
| You use a tool in a container | Docker Hub. `certutil` also gets a package of Alpine each time. |

## Files

Everything is in the data folder of the plugin, closed to other users: the profiles, the certificate, the saved requests
and the downloads. Cookies of captured profiles, the last answer and the HAR files are there too, and can have secrets. The
captured requests are only in memory. They go when the capture starts again, with the eraser, or when Noctalia closes.

A proxy with a password is saved with its profile. When the browser is captured, mitmproxy gets the password through its
input, not as an argument. When it is not, the browser asks for the password itself.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `capture_browsers` | `bool` | `true` | A clean browser starts captured. The page can change it for the next one. |
| `address_service` | `string` | `https://api.ipify.org` | Answers with the address of this computer. Empty asks nobody. |
| `panel_max_height` | `int` | `660` | The height of the panel, as far as the screen has room. |
| `first_port` | `int` | `18800` | The page of mitmproxy. The terminal has the next port, and each browser one after them. |
| `trusted_authorities` | `file` | empty | A PEM file with the authorities of your company, for sites that mitmproxy would refuse. |

Each `status` on a bar has its own:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `glyph` | `glyph` | `tools` | The icon. |

## IPC

```sh
noctalia msg plugin 8-six/devtools:service all open chromium
```

`open` starts a clean browser, `start` and `stop` turn the capture on and off, and `terminal` opens the captured terminal.
