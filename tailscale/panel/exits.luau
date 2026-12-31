--!strict
-- The exit nodes to choose from.

local network = require("../lib/network.luau")
local rows = require("./rows.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local M = {}

-- The one being changed to counts already: the program takes a moment.
function M.chosen(current: network.Network): string
  local exit = network.exit(current)

  if current.busy == "exit" then
    return current.busyValue or ""
  end

  return if exit then exit.address else ""
end

local function choice(view: views.View, id: string, name: string, address: string, value: string): rows.Row
  local isChosen = M.chosen(view.network) == address

  return {
    id = `exit:{id}`,
    mark = rows.dot(if isChosen then "primary" else "on_surface_variant", not isChosen),
    name = name,
    value = value,
    isStrong = isChosen,
    onClick = function()
      if view.network.busy == nil and not isChosen then
        view.handlers.send("exit", address)
      end
    end,
  }
end

function M.choices(view: views.View, width: number, maxRows: number): UiNode
  local exits = view.network.exits
  local count = #exits + 1
  local room = rows.room(width, count, maxRows)
  local children = {
    rows.draw(choice(view, "none", noctalia.tr("exit.none"), "", noctalia.tr("exit.none_detail")), room),
  }

  for i, device in exits do
    local value = if device.isOnline then "" else text.path(device)
    children[i + 1] = rows.draw(choice(view, device.id, text.exitName(device), device.address, value), room)
  end

  return rows.list(children, width, count, maxRows)
end

return table.freeze(M)
