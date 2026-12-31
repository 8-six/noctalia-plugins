# noctalia-plugins

Personal plugins for [Noctalia](https://github.com/noctalia-dev/noctalia), laid out like
[community-plugins](https://github.com/noctalia-dev/community-plugins).

| Plugin | What it does |
| --- | --- |
| [`8-six/grafana`](grafana/) | Grafana dashboards in the shell: cards, bar and desktop widgets, launcher |
| [`8-six/tailscale`](tailscale/) | Your tailnet: connect, pick an exit node, and see, ping and copy the address of your devices |
| [`8-six/vanilla-os`](vanilla-os/) | System, Flatpak, apt and apx updates of Vanilla OS: check, install, restart and go back |
| [`8-six/neko`](neko/) | A browser to share, with [`neko`](https://github.com/8-six/toolbox/tree/main/cmd/neko): start it, invite people and see who is watching |
| [`8-six/headphones`](headphones/) | QCY H3 Pro and SOUNDPEATS Capsule3 Pro+: noise control, equalizer, buttons and battery |
| [`8-six/monitor`](monitor/) | System monitor that opens from the bar: processor, memory, network, GPU, disks and processes |

## Install

Add this repository as a plugin source, then enable what you want:

```sh
noctalia msg plugins source add 8-six git https://github.com/8-six/noctalia-plugins
noctalia msg plugins enable 8-six/grafana
```

You can do the same in **Settings → Plugins**.

## Develop

You need [`just`](https://just.systems), [`dprint`](https://dprint.dev), `luau`, `luau-lsp`, `selene` and Python 3, plus
Go and `golangci-lint` for the daemon of the headphones plugin. On Arch, all but `luau-lsp` are in the official
repositories.

```sh
just check            # all but the Go code
just check-go         # the daemon of the headphones plugin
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
