#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts. $NOX_SCENARIO is one of the cases below, and
# `just nox sh fake <scenario>` changes to another while Noctalia runs.
set -euo pipefail
cd "$(dirname "$0")"

install -m 755 bin/* /usr/local/bin/
[[ ${NOX_SCENARIO:-} != unsupported ]] || rm /usr/local/bin/abroot
mkdir -p /etc/vso
echo '{"updates":{"schedule":"weekly","smart":true}}' >/etc/vso/config.json
fake "${NOX_SCENARIO:-available}"
{
  printf 'org.mozilla.firefox\tFirefox\t92.4 MB\n'
  printf 'com.github.tchx84.Flatseal\tFlatseal\t1.1 MB\n'
  printf 'org.gimp.GIMP\tGNU Image Manipulation Program\t148.0 MB\n'
  printf 'com.valvesoftware.Steam\tSteam\t12.3 MB\n'
  printf 'org.videolan.VLC\tVLC\t38.9 MB\n'
  printf 'org.example.Broken\tBroken\t2.0 MB\n'
} >/run/fake/apps
{
  printf 'Alpine Dev\tapk\n'
  printf 'arch\tpacman\n'
  printf 'fedora\tdnf\n'
  printf 'Broken\tnix\n'
} >/run/fake/subsystems
