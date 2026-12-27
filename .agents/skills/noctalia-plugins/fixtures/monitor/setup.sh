#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts. Without a scenario the plugin measures the container. With one it
# measures the invented computer of computer.luau: `idle`, `busy` or `small`, without a GPU. `off` turns the shell's own
# monitor off.
set -euo pipefail
cd "$(dirname "$0")"

case ${NOX_SCENARIO:-} in
'') exit 0 ;;
off)
  printf '[system.monitor]\nenabled = false\n' >"$HOME/.config/noctalia/20-off.toml"
  exit 0
  ;;
idle | busy | small) ;;
*)
  echo "setup.sh: unknown scenario $NOX_SCENARIO" >&2
  exit 1
  ;;
esac

# A plugin in the user's data directory wins over the repository's, so an edit needs `nox up` again.
plugin=$HOME/.local/share/noctalia/plugins/monitor
mkdir -p "$(dirname "$plugin")"
cp -r /plugins/monitor "$plugin"
sed "s/__SCENARIO__/$NOX_SCENARIO/" computer.luau >"$plugin/service/computer.luau"
