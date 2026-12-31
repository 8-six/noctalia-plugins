#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts. $NOX_SCENARIO is one of the scenarios of bin/fake, `missing` for
# a system without the tools of BlueZ, or `stopped` for one where BlueZ does not run.
set -euo pipefail
cd "$(dirname "$0")"

scenario=${NOX_SCENARIO:-h3}
install -m 755 bin/fake /usr/local/bin/
[[ $scenario != radio ]] || install -m 755 bin/socat /usr/local/bin/

if [[ $scenario == missing ]]; then
  rm -f /usr/bin/bluetoothctl
  exit 0
fi

# The rules of a session bus let anyone take the name of BlueZ.
mkdir -p /run/dbus
setsid dbus-daemon --session --nofork --address=unix:path=/run/dbus/system_bus_socket >/tmp/bus.log 2>&1 &
until [[ -S /run/dbus/system_bus_socket ]]; do sleep 0.05; done
[[ $scenario == stopped ]] || setsid fake serve "$scenario" >/tmp/fake.log 2>&1 &
