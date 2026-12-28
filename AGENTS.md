Plugins for [Noctalia](https://docs.noctalia.dev/noctalia/plugins/development/), one folder with its own README each, in
strict Luau. `headphones/headphonesd` is a program in Go that its plugin runs.

Skills live in `.agents/skills`. Load `luau-style` before touching a `.luau` file, `golang` before touching Go or its
configuration, `noctalia-plugins` before changing what a plugin declares, calls or draws, and `anti-slop` before writing
anything, this file included.

## Check

```sh
just check
just check-go    # after a change in Go, and `just prebuild`
```

If the change draws something, look at it in light and dark with `just up <plugin>`, then run `just nox problems`. Say
which checks you could not run.

## Plugins

- The folder has the name after the `/` of the id: `8-six/grafana` lives in `grafana/`. Everything in it ships to users.
  Mock servers and other test data go to `fixtures/` in the `noctalia-plugins` skill.
- What two plugins share lives in `shared/`, with its tests. Noctalia installs only the folder of a plugin, so each one has
  a copy of the files it uses: edit the original, then run `just shared`. Copy a file by hand the first time.
- Write in English. Text that users read goes to `translations/`, with `en.json` as the source.
- Bump `version` in `plugin.toml` with every change that users receive. `grafana/service.luau` repeats it in `VERSION`.
- CI writes `catalog.toml`. Leave it out of your commits.

## Go

Its only libraries are `cobra`, `golang.org/x/sys/unix` in place of `syscall`, and `godbus`. Ask before adding another.

## Security

These need a written reason in the review:

- Code built at run time: `loadstring`, `load`, `getfenv`, `setfenv`.
- A shell command built from a string. Pass a list to `noctalia.runAsync`, and declare the program under `dependencies`
  in `plugin.toml`.
- A path made from input that nothing validated.
- A secret outside the keyring or a `0600` file. Logs, `noctalia.state` and arguments are readable by others.
- Real addresses, names or data of a user in code, tests, fixtures or pictures.

## Commits

Commit to `main` once the check passes. Conventional commit with only a subject, unsigned, without trailers.
The author is the owner, `8-six <8-six@users.noreply.github.com>`, also when an agent commits.
