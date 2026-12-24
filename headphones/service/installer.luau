--!strict
-- Where headphonesd is, and how it gets there: install.sh builds it from the source that comes with the plugin.

local client = require("../lib/client.luau")
local shell = require("../lib/shell.luau")

local PROGRAM = "headphonesd"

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

-- Does nothing when the program is already of this source. False when it could not start.
function M.run(onStep: (client.Step) -> (), onDone: (boolean) -> ()): boolean
  local path, folder = own(), noctalia.pluginDir()

  if path == nil or folder == nil then
    return false
  end

  return noctalia.runStream(shell.stream({ "bash", `{folder}/install.sh`, path }), function(line)
    local decoded = noctalia.json.decode(line)

    if type(decoded) ~= "table" then
      noctalia.log(`headphones: install: {line}`)
    elseif decoded.step then
      onStep(decoded.step)
    elseif decoded.exit then
      onDone(decoded.exit == 0)
    end
  end)
end

return table.freeze(M)
