#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts. $NOX_SCENARIO is one of the scenarios of bin/headphonesd, or
# `missing`. `just nox sh headphonesd fake <scenario>` changes to another while Noctalia runs.
set -euo pipefail
cd "$(dirname "$0")"

[[ ${NOX_SCENARIO:-} != missing ]] || exit 0
install -m 755 bin/headphonesd /usr/local/bin/
headphonesd fake "${NOX_SCENARIO:-h3}"
