#!/usr/bin/env bash
# Runs inside the test container before Noctalia starts. $NOX_SCENARIO is ready, first, empty or off: what the agent of
# 1Password answers, and whether there are accounts. The keys are made up.
set -euo pipefail
cd "$(dirname "$0")"

install -m 755 bin/* /usr/local/bin/
mkdir -p ~/.1password ~/.ssh
printf '[user]\n\tname = Ana Souza\n\temail = ana@example.com\n' >~/.gitconfig
printf 'Host old.example\n  User ana\n' >~/.ssh/config
scenario=${NOX_SCENARIO:-ready}
[[ $scenario == off ]] || touch ~/.1password/agent.sock
[[ $scenario != empty ]] || touch ~/.1password/empty

if [[ $scenario == ready || $scenario == off ]]; then
  data=${XDG_STATE_HOME:-$HOME/.local/state}/noctalia/plugins/data/8-six/ssh-keys
  mkdir -p "$data"
  ./book.py "$data"
fi
