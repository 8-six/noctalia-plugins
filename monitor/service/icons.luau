--!strict
-- The icons of the apps in the list of processes.

local keys = require("../lib/keys.luau")
local process = require("../lib/process.luau")

export type Icons = { pathByApp: { [string]: string? }, isSought: { [string]: boolean? } }

local SIZE = 48
local BUDGET_SECONDS = 0.008 -- a search through the icon theme is slow, and the host ends a callback after 25 ms

local M = {}

function M.new(): Icons
  return { pathByApp = {}, isSought = {} }
end

-- A few new apps at a time: the next call goes on with the rest.
function M.find(self: Icons, processes: { process.Process })
  local startedAt = os.clock()
  local hasNew = false

  for _, current in processes do
    if self.isSought[current.app] then
      continue
    end

    local path = noctalia.appIconPath(current.app, SIZE)
    self.isSought[current.app] = true
    self.pathByApp[current.app] = path
    hasNew = hasNew or path ~= nil

    if os.clock() - startedAt > BUDGET_SECONDS then
      break
    end
  end

  if hasNew then
    noctalia.state.set(keys.ICONS, self.pathByApp)
  end
end

return table.freeze(M)
