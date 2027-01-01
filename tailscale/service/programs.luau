--!strict
-- Programs, for work that runs in a coroutine and waits for them.

local flow = require("../shared/flow.luau")

local QUICK_MS = 15000
local NOT_FOUND = 127

local M = {}

function M.run(command: { string }, ms: number?): CommandResult
  return flow.await(function(onDone)
    if not noctalia.runAsync(command, onDone, ms or QUICK_MS) then
      onDone({ exitCode = NOT_FOUND, stdout = "", stderr = `{command[1]} did not start`, timedOut = false })
    end
  end)
end

-- What `tailscale debug prefs` says, as it is.
function M.preferences(): any
  local result = M.run({ "tailscale", "debug", "prefs" })

  return if result.exitCode == 0 then (noctalia.json.decode(result.stdout)) else nil
end

return table.freeze(M)
