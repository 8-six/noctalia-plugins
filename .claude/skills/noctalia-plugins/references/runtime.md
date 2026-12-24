# Host functions

[Official page](https://docs.noctalia.dev/noctalia/plugins/development/runtime-api/). Signatures are in
`noctalia.d.luau`; here is what can go wrong.

Most calls answer at once. The ones that start work return whether it was **accepted**, and the result comes in the
callback. When that is `false`, the callback never runs, so handle both.

| At the same time, per entry | Limit |
| --- | --- |
| `runAsync` with a callback | 8, with 1 MB of output each, killed after 5 s by default and 60 s at most |
| `runStream`, `httpStream` | 4 of each, lines up to 64 KB |
| `http` and `download` | 8, and 64 MB for a body in memory |
| `readFileAsync` | 4, up to 4 MB each |
| `idle.watch`, `nightlight.watch` | 8 of each |
| `compositor.subscribe` | 4 |

## Network

- `response.ok` says that an answer came, not that it is good. Check `status` too.
- The host ends an `http` or a `download` after 30 s, and nothing can end it earlier. For a shorter wait, keep a
  deadline of your own and drop what arrives after it, as `grafana/service/client.luau` does. For a longer one, use
  `httpStream`.
- `allow_insecure_tls` only when the user turns it on for that address.
- With the shell offline (`shell.offline_mode`), requests fail. Say that instead of a network error.
- `httpStream` calls `onClose` once, also for an error status. Reconnecting is yours, with a growing wait.
- Build a query string with `noctalia.string.urlEncode`.

## Processes

- **Pass a list**: `noctalia.runAsync({ "git", "-C", path, "fetch" }, onDone)`. A string goes through a shell, where a
  value from outside becomes a command.
- Any user can read an argument list. A secret goes through standard input or a file only the user can read.
- `result.exitCode` and `result.timedOut` are both checked, and `stderr` goes to the log without the user's data.
- For work longer than a minute, `runStream`. The host ends it with the entry.
- `noctalia.openPath`, `openSettings`, `togglePanel` and `setWallpaper` replace a call to the `noctalia` program.

## Files and secrets

- **Write only in `noctalia.pluginDataDir()`.** The plugin's own directory, where relative paths point, is replaced on
  every update.
- `writeFile` creates a file as `0600`, and keeps the mode of one that exists.
- Write to a temporary name and `renameFile` over the old one, so that a crash does not leave half a file.
- A password goes to the keyring with `secret-tool`, with a `0600` file as the fallback. It is never in
  `noctalia.state`, the log, an argument list or a setting without `secret = true`.

## Time and data

- `noctalia.nowMs()` is the wall clock and jumps after a sleep. `os.time()` and `formatTime` count whole seconds.
- Use `noctalia.timeFormat()` and `dateFormat()`, which follow the user's choice, instead of a format of your own.
- `nil` often means "not yet": `calendarEvents()`, `cpuCores()`, `systemStats().gpu.tempC`. Show it as unknown, not as
  zero.
- `systemStats()` changes only at the interval the user configured. GPU data needs `setGpuMonitoring(true)` while it
  shows, and `false` in `onClose`.
- `noctalia.json.decode` returns `nil, err`, and what it returns is `any`: check it.

## Text

- Everything a user reads comes from `noctalia.tr(key, { name = value })`, or `noctalia.trp(key, count)` when it
  depends on a number. `en.json` is the source, and a missing key shows as the key.
- Translate whole sentences. A sentence put together from parts is wrong in the next language.
- **Say what failed and what to do next.** The raw answer goes to the log.

## Log

`noctalia.log` is the one that reaches the shell's log; `print` does not. Start a message with the plugin's name, and
keep addresses, queries and data out of it.
