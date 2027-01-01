# noctalia-plugins

Personal plugins for [Noctalia](https://github.com/noctalia-dev/noctalia), laid out like
[community-plugins](https://github.com/noctalia-dev/community-plugins).

| Plugin | What it does |
| --- | --- |
| [`8-six/grafana`](grafana/) | Grafana dashboards and alerts in the shell, read-only: cards, bar and desktop widgets, launcher |
| [`8-six/ssh-keys`](ssh-keys/) | The right 1Password SSH key, name and signature for each GitHub account, organization and domain |
| [`8-six/tailscale`](tailscale/) | Your tailnet: connect, pick an exit node, send files, and see how your devices are reached |
| [`8-six/vanilla-os`](vanilla-os/) | System, Flatpak, apt and apx updates of Vanilla OS: check, install, restart and go back |
| [`8-six/neko`](neko/) | A browser to share, in Podman or Docker: start it, invite people through Tailscale and see who is watching |
| [`8-six/headphones`](headphones/) | QCY H3 Pro and SOUNDPEATS Capsule3 Pro+: noise control, equalizer, buttons and battery |
| [`8-six/monitor`](monitor/) | System monitor that opens from the bar: processor, memory, network, GPU, disks and processes, with warnings |
| [`8-six/claude-usage`](claude-usage/) | The limits of your Claude plans in the bar, and the tokens, cost and sessions of Claude Code for each account |
| [`8-six/devtools`](devtools/) | Capture the traffic of a browser with mitmproxy, open clean profiles, talk to servers, and look at hosts, ports and containers |

## Install

Add this repository as a plugin source, then enable what you want:

```sh
noctalia msg plugins source add 8-six git https://github.com/8-six/noctalia-plugins
noctalia msg plugins enable 8-six/grafana
```

You can do the same in **Settings → Plugins**.

## Develop

You need [`just`](https://just.systems), [`dprint`](https://dprint.dev), `luau`, `luau-lsp`, `selene` and Python 3.
On Arch, all but `luau-lsp` are in the official repositories.

```sh
just check            # format, lint, types and tests
just new my-plugin    # start a plugin
just up grafana       # run it in a headless Noctalia, in podman or docker
just nox look         # and take a picture
```

- [AGENTS.md](AGENTS.md): the rules of the repository.
- [`.agents/skills`](.agents/skills): the code standards (`luau-style`, `golang`), how to build, run and record a plugin
  (`noctalia-plugins`), and how to write (`anti-slop`).
- [Plugin development docs](https://docs.noctalia.dev/noctalia/plugins/development/): the API.

`.zed/settings.json` sets up [Zed](https://zed.dev) with its Luau extension: types of the Noctalia API and dprint.

`catalog.toml` lists the plugins for the store. CI rebuilds it on every push to `main`.
