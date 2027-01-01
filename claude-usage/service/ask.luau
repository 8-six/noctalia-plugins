--!strict
-- Asks Claude Code for the limits of one account, which costs no tokens. The program looks after the login by itself:
-- nothing here reads a token.

local flow = require("../shared/flow.luau")
local folders = require("../lib/folders.luau")
local limits = require("../lib/limits.luau")
local log = require("../lib/log.luau")

export type Result = { kind: "reply", reply: limits.Reply } | { kind: "missing" | "old" | "failed" }

local LONGEST_MS = 30000
local NOT_FOUND = 127

-- $1 the folder, or nothing for the default one. A session started by the shell may not have the folders where the
-- installers put the program. Safe mode leaves hooks, plugins and servers of the user out.
local SCRIPT = [==[
PATH="$PATH:$HOME/.local/bin:$HOME/.claude/local:$HOME/.bun/bin:$HOME/.npm-global/bin:/usr/local/bin:/opt/homebrew/bin"
export PATH DISABLE_AUTOUPDATER=1
if [ -n "$1" ]; then export CLAUDE_CONFIG_DIR="$1"; else unset CLAUDE_CONFIG_DIR; fi
command -v claude >/dev/null || exit 127
cd "$HOME" || exit 1
echo '{"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}' |
  claude -p --input-format stream-json --output-format stream-json --verbose --no-session-persistence --safe-mode
]==]

local M = {}

local function answerOf(output: string): any
  for line in string.gmatch(output, "[^\n]+") do
    if string.find(line, '"control_response"', 1, true) then
      return (noctalia.json.decode(line))
    end
  end

  return nil
end

-- Waits.
function M.limits(folder: folders.Folder): Result
  local command = { "sh", "-c", SCRIPT, "sh", if folder.isDefault then "" else folder.path }
  local result: CommandResult = flow.await(function(onDone)
    if not noctalia.runAsync(command, onDone, LONGEST_MS) then
      onDone({ exitCode = 1, stdout = "", stderr = "sh did not start", timedOut = false })
    end
  end)

  if result.exitCode == NOT_FOUND then
    return { kind = "missing" }
  end

  local answer = answerOf(result.stdout)
  local reply = limits.read(answer)

  if reply then
    return { kind = "reply", reply = reply }
  end

  log.warn(`no limits: exit {result.exitCode}{if result.timedOut then ", it took too long" else ""}`)

  return { kind = if answer ~= nil or string.find(result.stderr, "unknown option", 1, true) then "old" else "failed" }
end

return table.freeze(M)
