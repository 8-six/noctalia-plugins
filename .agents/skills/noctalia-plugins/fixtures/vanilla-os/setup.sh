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
