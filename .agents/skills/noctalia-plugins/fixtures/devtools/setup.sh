#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts. $NOX_SCENARIO is one of the cases of bin/fake.
set -euo pipefail
cd "$(dirname "$0")"

install -m 755 bin/fake /usr/local/bin/fake
fake "${NOX_SCENARIO:-shop}"
setsid -f fake serve >/dev/null 2>&1
