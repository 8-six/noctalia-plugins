--!strict
-- Which disk the panels show the details of: the one chosen in a panel, or else the one of the settings.

local keys = require("./keys.luau")
local log = require("./log.luau")
local storage = require("../shared/storage.luau")

local FILE = "disk.json"

local M = {}

-- Where the chosen one is mounted, or nil.
function M.chosen(): string?
  local saved: any = storage.read(FILE)
  return if type(saved) == "table" and type(saved.path) == "string" then saved.path else nil
end

function M.path(): string
  return M.chosen() or tostring(noctalia.getConfig("disk") or "/")
end

-- nil goes back to the one of the settings. The service hears of it at once.
function M.choose(mount: string?)
  local isSaved, err = storage.write(FILE, { path = mount })

  if isSaved then
    noctalia.state.set(keys.DISK, noctalia.nowMs())
  else
    log.warn(`cannot save the chosen disk: {err}`)
  end
end

return table.freeze(M)
