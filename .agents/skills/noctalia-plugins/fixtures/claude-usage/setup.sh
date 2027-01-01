#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts. $NOX_SCENARIO is ready, one (account), many, trouble (no limits),
# empty (no folder) or missing (no program). The accounts are made up.
set -euo pipefail
cd "$(dirname "$0")"

scenario=${NOX_SCENARIO:-ready}
[[ $scenario == missing ]] || install -m 755 bin/claude /usr/local/bin/
[[ $scenario == empty ]] || ./seed.py "$scenario"
