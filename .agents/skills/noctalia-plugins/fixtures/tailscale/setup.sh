#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts. $NOX_SCENARIO is one of the cases of bin/fake, and
# `just nox sh fake <scenario>` changes to another while Noctalia runs.
set -euo pipefail
cd "$(dirname "$0")"

install -m 755 bin/* /usr/local/bin/
fake "${NOX_SCENARIO:-running}"
[[ ${NOX_SCENARIO:-} != missing ]] || rm /usr/local/bin/tailscale
