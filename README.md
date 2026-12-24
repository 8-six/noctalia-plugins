# noctalia-plugins

Personal plugins for [Noctalia](https://github.com/noctalia-dev/noctalia), laid out like
[community-plugins](https://github.com/noctalia-dev/community-plugins).

![The Grafana plugin](grafana/docs/expanded.webp)

| Plugin | What it does |
| --- | --- |
| [`8-six/grafana`](grafana/) | Grafana dashboards in the shell: cards, bar and desktop widgets, launcher |

## Install

Add this repository as a plugin source, then enable what you want:

```sh
noctalia msg plugins source add 8-six git https://github.com/8-six/noctalia-plugins
noctalia msg plugins enable 8-six/grafana
```

You can do the same in **Settings → Plugins**.

## Develop

You need [`just`](https://just.systems), `luau`, `luau-lsp`, `selene`, `stylua` and Python 3. On Arch, all but `luau-lsp`
are in the official repositories.

```sh
just check            # everything CI runs
just new my-plugin    # start a plugin
just up grafana       # run it in a headless Noctalia, in podman or docker
just nox look         # and take a picture
```

- [AGENTS.md](AGENTS.md): the rules of the repository.
- [`luau-style` skill](.claude/skills/luau-style/SKILL.md): the code standards.
- [`noctalia-plugins` skill](.claude/skills/noctalia-plugins/SKILL.md): how the host behaves, and how to run, look at,
  drive and record a plugin.
- [Plugin development docs](https://docs.noctalia.dev/noctalia/plugins/development/): the API.

`.zed/settings.json` sets up [Zed](https://zed.dev) with its Luau extension: types of the Noctalia API and stylua.

`catalog.toml` lists the plugins for the store. CI rebuilds it on every push to `main`.
