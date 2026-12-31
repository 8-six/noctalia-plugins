--!strict
-- Where headphonesd is, and how it gets there: install.sh builds it from the source that comes with the plugin.

local client = require("../lib/client.luau")
local log = require("../lib/log.luau")
local shell = require("../lib/shell.luau")

local PROGRAM = "headphonesd"
local NO_GO = 3 -- the exit code of install.sh

local M = {}

-- The one that the plugin built, there or not.
local function own(): string?
  local folder = noctalia.pluginDataDir()

  return if folder then `{folder}/{PROGRAM}` else nil
end

-- One in PATH was put there on purpose, so it comes first. nil when there is none.
function M.find(): string?
  if noctalia.commandExists(PROGRAM) then
    return PROGRAM
  end

  local path = own()

  return if path and noctalia.fileExists(path) then path else nil
end

-- Whether an update of the plugin may bring another source for it.
function M.isOwn(path: string): boolean
  return path == own()
end

-- Builds nothing when the program is already of this source. False when it could not start.
function M.run(onBuild: () -> (), onDone: (client.Problem?) -> ()): boolean
  local path, folder = own(), noctalia.pluginDir()

  if path == nil or folder == nil then
    return false
  end

  return noctalia.runStream(shell.stream({ "bash", `{folder}/install.sh`, path }), function(line)
    local decoded = noctalia.json.decode(line)

    if type(decoded) ~= "table" then
      log.warn(`install: {line}`)
    elseif decoded.isBuilding then
      onBuild()
    elseif decoded.exit then
      onDone(if decoded.exit == 0 then nil elseif decoded.exit == NO_GO then "no_go" else "failed")
    end
  end)
end

return table.freeze(M)
