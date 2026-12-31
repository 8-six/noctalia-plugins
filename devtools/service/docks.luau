--!strict
-- Looks at the containers of both engines, acts on one, and follows the log of one.

local commandLine = require("../shared/command.luau")
local commands = require("./commands.luau")
local containers = require("../lib/containers.luau")
local files = require("../lib/files.luau")
local flow = require("../shared/flow.luau")

-- Some systems have a `docker` that is Podman.
local ENGINES = [[engines=; for engine in podman docker; do
  command -v "$engine" >/dev/null || continue
  [ "$engine" = docker ] && docker --version 2>/dev/null | grep -qi podman && continue
  engines="$engines $engine"
done
]]
local LOOK = ENGINES
  .. [[format='{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.State}}\t{{.Status}}\t{{.Ports}}'
tab=$(printf '\t')
for engine in $engines; do
  list=$("$engine" ps --all --format "$format" 2>&1) || { echo "problem $(printf '%s' "$list" | head -n 1)"; continue; }
  echo "engine $engine"; [ -n "$list" ] && printf '%s\n' "$list" | sed "s/^/container $engine$tab/"
done
exit 0]]
local USE = ENGINES
  .. [[tab=$(printf '\t'); for engine in $engines; do
  "$engine" stats --no-stream --format '{{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}' 2>/dev/null | sed "s/^/$engine$tab/" &
done; wait]]
local SHELL = "command -v bash >/dev/null && exec bash; exec sh"
local ACTION_MS = 45000 -- an engine gives a program ten seconds to end
-- The host draws 256 lines at most.
local LOG = [["$1" logs --tail 250 "$2" 2>&1 | cut -c 1-1000]]
local LOG_MS = 2000 -- between two looks at it

local shown: {}? = nil -- stands for the log that is followed

local M = {}

function M.look(): containers.Containers
  return containers.read(commands.run({ "sh", "-c", LOOK }).stdout, noctalia.nowMs())
end

-- Takes about two seconds, since a share of a processor needs time to be measured.
function M.addUse(all: containers.Containers)
  containers.addUse(all, commands.run({ "sh", "-c", USE }).stdout)
end

function M.act(own: containers.Container, action: "start" | "stop" | "restart")
  local result = commands.run({ own.engine, action, own.id }, ACTION_MS)

  if result.exitCode ~= 0 then
    commands.fail("container", commands.lastLine(result.stderr))
  end
end

function M.terminal(own: containers.Container)
  noctalia.runInTerminal(commandLine.words({ own.engine, "exec", "--interactive", "--tty", own.id, "sh", "-c", SHELL }))
end

function M.leave()
  shown = nil
end

-- Keeps the last lines in files.LOG until `leave`. `onNews` runs after each change of it. A stream would lose lines, since
-- the host has room for few that come at once.
function M.follow(own: containers.Container, onNews: () -> ())
  local path = files.path(files.LOG) or ""
  local turn = {}
  local before: string? = nil
  shown = turn

  while shown == turn do
    local output = commands.run({ "sh", "-c", LOG, "sh", own.engine, own.id }).stdout

    if output ~= before and shown == turn then
      before = output
      noctalia.writeFile(path, containers.log(output))
      onNews()
    end

    flow.sleep(LOG_MS)
  end
end

return table.freeze(M)
