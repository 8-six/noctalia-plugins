#!/usr/bin/env bash
# Container entry point: dbus, headless sway, the plugin fixture, then Noctalia.
set -euo pipefail

mkdir -p "$XDG_RUNTIME_DIR" /out "$HOME/.config/noctalia"
chmod 0700 "$XDG_RUNTIME_DIR"
rm -f "$XDG_RUNTIME_DIR"/{display,swaysock,pointer}

export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --nofork --nopidfile &

sway --config /etc/nox/sway.conf >/out/sway.log 2>&1 &
for _ in $(seq 100); do
  [[ -s $XDG_RUNTIME_DIR/swaysock ]] && break
  sleep 0.1
done
WAYLAND_DISPLAY=$(<"$XDG_RUNTIME_DIR/display")
SWAYSOCK=$(<"$XDG_RUNTIME_DIR/swaysock")
export WAYLAND_DISPLAY SWAYSOCK

virtual-pointer >/out/pointer.log 2>&1 &

cp /etc/nox/noctalia.toml "$HOME/.config/noctalia/00-base.toml"
data=$HOME/.local/state/noctalia/plugins/data
if [[ -d /data ]]; then
  id=$(sed -n 's/^id = "\(.*\)"/\1/p' "/plugins/$NOX_PLUGIN/plugin.toml" | head -1)
  mkdir -p "$data/$id"
  cp -r /data/. "$data/$id/"
fi

fixture=/plugins/.agents/skills/noctalia-plugins/fixtures/${NOX_PLUGIN:-}
if [[ -n ${NOX_PLUGIN:-} && -d $fixture ]]; then
  [[ -f $fixture/noctalia.toml ]] && cp "$fixture/noctalia.toml" "$HOME/.config/noctalia/10-fixture.toml"
  # Seeds data and starts mock servers; must return (background anything long-lived).
  [[ -x $fixture/setup.sh ]] && NOX_DATA_ROOT="$data" "$fixture/setup.sh"
fi

touch "$XDG_RUNTIME_DIR/ready"
exec noctalia >/out/noctalia.log 2>&1
