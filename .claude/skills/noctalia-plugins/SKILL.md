---
name: noctalia-plugins
description: Build Noctalia plugins, and run, look at, drive and measure them in a real headless Noctalia. Use when adding a plugin, changing its manifest, settings, entries or what it draws, calling a noctalia.* or ui.* function, tracking down a warning or a bug in one, or taking screenshots and thumbnails.
---

# Noctalia plugins

A plugin is a `plugin.toml` and one Luau script per entry (bar widget, panel, service…). Each entry runs in a VM of
its own, off the UI thread, on a CPU budget, and talks to the others through `noctalia.state`.

**Source of truth, in this order:**

1. [`noctalia.d.luau`](../../../noctalia.d.luau) at the root of the repo: every function and prop, its type and its
   API level. Search it before you write a call. The host logs and skips a prop it does not know.
2. The references below: what the signatures do not say, such as limits, defaults and behavior that surprises.
3. The [official docs](https://docs.noctalia.dev/noctalia/plugins/development/), one page per reference. The same
   pages are in the shell's repository under `docs/user/plugins/development/`, beside the source that settles a doubt
   (`src/scripting/`, `lib/ui/controls/`).

## Change a plugin

1. Read the references your change touches:
   - **Manifest** (`plugin.toml`: entries, panel size, settings, actions, API level, catalog):
     [`manifest.md`](references/manifest.md).
   - **Entry scripts** (callbacks, ticks, scroll, launcher, service, reload, budget, `noctalia.state`):
     [`entries.md`](references/entries.md).
   - **Drawing** (`ui.*`, layout, callbacks of controls, drag and drop, motion, color): [`ui.md`](references/ui.md).
   - **Sizes and corners** (any `radius`, `gap`, `padding`, `fontSize`, border or duration, and settings about them):
     [`tokens.md`](references/tokens.md).
   - **Host functions** (`noctalia.*`: HTTP, processes, files, secrets, time, translations):
     [`runtime.md`](references/runtime.md).
   - **The test container** (driving it, recording motion, fixtures, scenarios): [`nox.md`](references/nox.md).
   For the Luau itself, use the [`luau-style`](../luau-style/SKILL.md) skill.
2. Run the loop until what you see is what was asked:

   ```sh
   just up grafana                                  # the first run builds the image, a few minutes
   just nox msg panel-toggle 8-six/grafana:dashboard
   just nox look panel.jpg "830,0 900x900" 830      # then read .nox/panel.jpg
   # edit the code: Noctalia reloads the plugin by itself
   just nox problems                                # exits 1 if the plugin logged a warning or an error
   ```

3. Look at every state the change can reach: empty, loading, with data, old data, an error, long text, light and dark
   (`just nox msg theme-mode-set light`), and pt-BR (`NOX_LANG=pt_BR.UTF-8 just up grafana`).
4. Bump `version`, and update the plugin's `README.md` when a setting, an entry or a command changed.
5. Run `just check`, `just nox lint /plugins/<name>`, and `just nox problems` after a fresh `just up`. Done when the
   three are clean and step 3 has no state left. Where the container cannot run, say so and name what nobody has seen.

## New plugin

1. `just new <name>` copies [template/](template/): a bar widget, a panel, a module with a test, translations and a
   fixture. It passes `just check` as it is.
2. Edit `plugin.toml`. Its `description`, up to 120 characters, is what the store shows.
3. Build it with the steps above.
4. Fill in `README.md` after [README_TEMPLATE.md](../../../README_TEMPLATE.md), and add a row to the table in the root
   `README.md`.
5. `just nox thumbnail <name> "x,y WxH"` writes the 960×540 `thumbnail.webp` from a 16:9 region of the screen.

Done when the steps of "Change a plugin" are, and the plugin's page has no line left from the template.
