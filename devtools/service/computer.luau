--!strict
-- Looks at the ports and the connections of this computer, and ends a program that holds one.

local commands = require("./commands.luau")
local computers = require("../lib/computer.luau")
local plan = require("../lib/plan.luau")

-- `ss` gives no more than the name of a program, and only of the user's own. Behind the resolver of systemd stand the
-- servers that it asks.
local LOOK = [[ss=$1; PATH="$(dirname "$ss"):$PATH:/usr/sbin:/sbin"; export PATH
listen=$("$ss" -Htulnp) || exit; printf '%s\n' "$listen" | sed 's/^/listen /'
"$ss" -Htnp state established | sed 's/^/open /'
echo "addresses $(ip -j addr | tr -d '\n')"; echo "route $(ip -j route show default | tr -d '\n')"
for path in /sys/class/net/*/speed; do
  speed=$(cat "$path" 2>/dev/null) && echo "speed $(basename "$(dirname "$path")") $speed"
done
names=/etc/resolv.conf
grep -q '^nameserver 127\.0\.0\.53' "$names" && [ -f /run/systemd/resolve/resolv.conf ] && names=/run/systemd/resolve/resolv.conf
sed -n 's/^nameserver \([^ ]*\).*/server \1/p' "$names"
for pid in $(printf '%s\n' "$listen" | grep -o 'pid=[0-9]*' | tr -d 'pid=' | sort -u); do
  printf 'program %s %s\t%s\n' "$pid" "$(readlink "/proc/$pid/cwd")" "$(tr '\0\n' '  ' <"/proc/$pid/cmdline" | head -c 400)"
done
exit 0]]
-- The number may be of another program by now.
local END = [[[ "$(cat "/proc/$1/comm")" = "$2" ] && kill "$1"]]

local M = {}

function M.look(runner: plan.Runner): computers.Computer
  local result = commands.run({ "sh", "-c", LOOK, "sh", runner.path or "ss" })

  if result.exitCode ~= 0 then
    commands.fail("computer", commands.lastLine(result.stderr))
  end

  return computers.read(result.stdout, noctalia.expandPath("~"))
end

function M.finish(pid: string, program: string)
  local result = commands.run({ "sh", "-c", END, "sh", pid, program })

  if result.exitCode ~= 0 then
    commands.fail("finish", commands.lastLine(result.stderr))
  end
end

return table.freeze(M)
