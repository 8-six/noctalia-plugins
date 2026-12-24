--!strict
-- How an entry reads what the service publishes and asks it to act.

local headset = require("./headset.luau")
local keys = require("./keys.luau")

-- missing: headphonesd is not installed. stopped: it ended, and the service starts it again.
export type Program = "missing" | "installing" | "starting" | "running" | "stopped"
export type Step = "download" | "build"

export type Snapshot = {
  program: Program,
  step: Step?, -- of an installation
  hasInstallFailed: boolean?,
  headsets: { headset.Headset },
  refused: string?, -- the last setting the headphones did not take, for a moment
}

export type Action = "set" | "release" | "resume" | "install"
export type Command = { address: string?, action: Action, key: string?, value: any, t: number }

local STARTING: Snapshot = { program = "starting", headsets = {} }

local M = {}

function M.snapshot(): Snapshot
  return noctalia.state.get(keys.SNAPSHOT) or STARTING
end

local function send(address: string?, action: Action, key: string?, value: any)
  local command: Command = { address = address, action = action, key = key, value = value, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

function M.set(address: string, key: string, value: any)
  send(address, "set", key, value)
end

function M.release(address: string)
  send(address, "release")
end

-- Takes the controls back, and tries at once when they could not be reached.
function M.resume(address: string)
  send(address, "resume")
end

function M.install()
  send(nil, "install")
end

function M.openPanel()
  if noctalia.state.get(keys.PANEL_OPEN) ~= true then
    noctalia.togglePanel(keys.PANEL_ID)
  end
end

return table.freeze(M)
