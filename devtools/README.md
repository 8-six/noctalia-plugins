# Devtools

See what a browser asks for, from your shell. It opens clean browsers whose traffic goes through
[mitmproxy](https://mitmproxy.org), and has an HTTP client that can send a request as a browser would.

![The panel under the bar, with the traffic of a shop and the HTTP client in windows of their own](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/devtools` |
| Entries | Bar widget: `status`; panels: `panel`, and the windows `traffic`, `client`, `host`, `converter`, `proxies`, `ports` and `containers`; service: `service` |

## Requirements

`curl` is needed. Each other tool serves one part, and the rest works without it:

| Tool | For | From the system | Container | Download |
| --- | --- | --- | --- | --- |
| [mitmproxy](https://mitmproxy.org) 12 | Capturing | yes | yes | yes, about 100 MB |
| [curl-impersonate](https://github.com/lexiforest/curl-impersonate) | Sending as a browser | yes | yes | yes |
| `python3` | WebSocket and SSE, looking at a host, and the country of a proxy | yes | yes | no |
| `ss` and `ip`, of iproute2 | Seeing the ports of this computer | yes | no | no |
| Podman or Docker | Seeing your containers, and running the tools above in one | yes | no | no |
| `certutil`, of NSS | Capturing Firefox and its relatives | yes | yes | no |
| [Camoufox](https://github.com/daijro/camoufox) | A Firefox against fingerprinting | yes | no | yes, some hundreds of megabytes |
| Chromium, Chrome, Firefox and others | Browsing | yes, or Flatpak | no | no |

The plugin takes the one of the system first, then a container in Podman or Docker, then a download. **Tools** changes that, or
takes the path of a program that you have elsewhere. A download is checked against its hash, stays in the data folder of
the plugin, and has a button that removes it.

## Usage

Add `status` in **Settings → Bar**. The icon has the color of the theme while something is captured or open, and
blinks while a tool downloads or a capture starts. A click opens
the panel, with the last requests, the browsers and the tools. The command opens a page of it: `browsers`, `host`,
`converter`, `proxies`, `ports`, `containers` or `tools`.

```sh
noctalia msg panel-toggle 8-six/devtools:panel
noctalia msg panel-open 8-six/devtools:panel browsers
```

**Traffic** and **HTTP client** are windows, and the button in the corner of a tool opens it as one too. A window stays
open beside your browser while you work, and several can be open at once. Each has a command:

```sh
noctalia msg panel-toggle 8-six/devtools:traffic
```

The windows have a fixed size, and cannot be dragged. The settings of the plugin say where on the screen each one opens.

- **Browsers** opens a clean browser with a click, captured or direct. When it closes, the plugin asks whether to keep its
  profile. One that was cut off, by a restart for example, is still there to continue. **Other** takes any program with your
  own flags, a proxy and a language.
- **Terminal** opens a terminal whose programs are captured.
- **Traffic** lists the requests as they happen. A click shows the headers, the body and where the time went. **Repeat**
  takes the request to the HTTP client, and **Copy** gives it as curl, Python or Go. The buttons at the top pause, clear,
  save a HAR file, open mitmweb and stop.
- **Origin** finds which answer brought something that a page shows. It looks for `199.90` as `199,90` and
  as `19990` cents too, in JSON, in the data inside a page, in HTML, in text and in headers, and gives the way to it, such
  as `items[0].price`.
- **Compare** puts two captured requests beside each other, such as one of a browser and one of your script, and shows what
  is different: the TLS fingerprint of the client as [JA4](https://github.com/FoxIO-LLC/ja4), the version of HTTP, the
  order of the headers, their values and the answers.
- **Rules** block a request, change a header of it, delay it, answer it with a file or a status, or send a host to another
  address. A rule is for hosts, paths or whole addresses, with `*` for anything. The dots beside an open request have
  a button that makes one for it.
- **HTTP client** keeps requests in folders, with variables such as `{{base}}`. A request can go out as a browser, and with the
  cookies of a profile. It can go out up to 200 times to measure how long the answers take and when the limit comes. The
  clipboard or a file brings in a curl command, a HAR file, or an OpenAPI document in JSON. The funnel finds which headers
  and cookies a `GET`, `HEAD` or `OPTIONS` needs, by sending it without each of them, one request after the other.
- **WebSocket** and **SSE**, beside HTTP in the same window, keep a connection open and list the messages with their time and
  size. A click shows a whole one, with JSON on lines of its own. The box below sends, and **Sent** brings back the last
  messages. They use the cookies, the proxies, the headers and the variables that a request can use.
- **Host** looks at a name, an address or a link: whether it answers and how fast, the way there, a few usual ports, its
  names in the DNS, its certificate, and whose network it is. A button asks other DNS servers for the same name.
- **Proxies** keeps yours, one by one or from a pasted list, and tries them all at once: which answer, how fast, and where
  they come out. A profile and a request of the HTTP client can pick one of them.
- **Containers** lists those of Podman and Docker, with their ports and what they use. A click follows the log of one, and
  has buttons to open a terminal in it, start it, stop it and start it again. It does not remove any.
- **Converter** recognizes what you paste and decodes it: Base64, a JWT, an encoded address, a time, a schedule of cron, a
  network, a color, a curl command. The steps can be changed and kept, `.items[].sku` picks from JSON, and the result shows
  as a QR code too. It needs no program, and nothing that you paste leaves the panel. Only the first 30 000 letters count.
- **Ports** shows the addresses of this computer, the ports that are open with the program and the project behind each, whether
  other computers reach them, and who is connected to whom. A click on a port opens it, copies it or ends its program.

What it cannot do:

- An application that accepts only its own certificate cannot be read.
- A captured site sees the TLS fingerprint of mitmproxy, not the one of the browser. Open the browser direct where that
  matters.
- A proxy of the kind SOCKS works without a capture only.
- It lists the last 400 requests. **Origin** looks into the last 2000, at the first 5 MB of each answer.
- The JA4 of a request is what the browser or the script sent to mitmproxy, not what the site saw.
- What a request needs is a guess: an answer counts as good when its status, its type and about its size stay the same.
- Not every router on the way to a host answers. Where ping does not get through, **Host** measures how long it takes to
  connect.
- WebSocket and SSE go out as Python, not as a browser: only the headers can look like one. They keep
  the last 250 messages and do not connect again by themselves. SSE sends a `GET`.
- The ports of other users, such as those of the system, show without a program. **On the network** says what a program
  listens to. A firewall can still be in the way.
- A rule applies to new requests only. With mitmproxy in a container, the file of a rule is copied when the rules change
  or the capture starts, not read at each request.

## Permissions

The plugin runs as you and never asks for an administrator. It listens on `127.0.0.1` only. While the capture is on, other
users of this computer can reach those ports.

The certificate of mitmproxy is made on this computer. Only the profiles that the plugin opens and its terminal trust it,
never the system. Chromium gets the hash of its key as an argument, and Firefox gets a certificate store in the profile.

The plugin reaches the network for these:

| When | Where |
| --- | --- |
| The panel or a window is open | The address service of the settings, at most every ten minutes |
| You download a tool | `downloads.mitmproxy.org`, or the releases on GitHub |
| You try a proxy | The address service, through the proxy. Team Cymru hears the address that it comes out of. |
| You look at a host | The host, its DNS servers, and Team Cymru, which hears the address to tell whose network it is |
| You compare DNS servers | `1.1.1.1`, `8.8.8.8` and `9.9.9.9` hear the name |
| You use a tool in a container | Docker Hub. `certutil` also gets a package of Alpine each time. |

## Files

Everything is in the data folder of the plugin, closed to other users: the profiles, the certificate, the saved requests,
the rules and the downloads. Cookies of captured profiles, the last answer, the last search, the last comparison, the
messages of the last WebSocket or SSE and the HAR files are there too, and can have secrets. The captured requests are
only in memory. They go when the capture starts again, with the eraser, or when Noctalia closes.

The proxies are there with their passwords, and a profile has a copy of its own. When the browser is captured, mitmproxy
gets the password through its input, not as an argument. When it is not, the browser asks for the password itself.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `capture_browsers` | `bool` | `true` | A clean browser starts captured. The page can change it for the next one. |
| `address_service` | `string` | `https://api.ipify.org` | Answers with the address of this computer. Empty asks nobody. |
| `panel_max_height` | `int` | `800` | The height of the panel, as far as the screen has room. |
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
