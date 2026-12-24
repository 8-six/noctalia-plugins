#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts.
set -euo pipefail
cd "$(dirname "$0")"

export PYTHONDONTWRITEBYTECODE=1
python3 seed.py "${NOX_SCENARIO:-}"
python3 mock_grafana.py >/out/mock_grafana.log 2>&1 &
