--!strict
-- What every design says of its cards, and what is true of a card in all of them.

local bento = require("../shared/bento.luau")
local views = require("./view.luau")

export type Size = { width: number, height: number, rows: number }

-- A small card. Without a value, `foot` has its line too.
export type Tile = {
  detail: UiNode?,
  value: string?,
  beside: string?, -- at the end of the line of the value
  color: UiColor?,
  foot: (width: number, height: number) -> UiNode,
}

-- A large card: the numbers beside its title, and what is under them.
export type Plot = { numbers: { UiNode }, body: (width: number, height: number) -> UiNode }

-- Draws a card with the look that it has of its own.
export type Paint = (id: string, draw: () -> UiNode) -> UiNode

export type Design = {
  width: number,
  ids: { string }, -- of the cards, in order
  meters: { string }, -- the cards with a meter in the style of the settings
  height: (view: views.View) -> number, -- of `usual`
  usual: (view: views.View, paint: Paint) -> UiNode, -- until the user moves something
  start: (view: views.View) -> bento.Places, -- the nearest that the grid has to it
  draw: (id: string, view: views.View, size: Size) -> UiNode,
}

export type Kind = {
  glyph: string,
  least: bento.Least,
  size: bento.Least, -- until the user gives it another one
  hasChart: boolean?, -- of its history
}

local RESOURCE: bento.Least, RESOURCE_SIZE: bento.Least = { w = 2, h = 2 }, { w = 4, h = 2 }

local KINDS: { [string]: Kind? } = {
  processor = { glyph = "cpu", least = RESOURCE, size = RESOURCE_SIZE, hasChart = true },
  cores = { glyph = "chart-bar", least = { w = 5, h = 3 }, size = { w = 6, h = 3 } },
  memory = { glyph = "stack-2", least = RESOURCE, size = RESOURCE_SIZE, hasChart = true },
  graphics = {
    glyph = "device-desktop",
    least = RESOURCE,
    size = RESOURCE_SIZE,
    hasChart = true,
  },
  network = { glyph = "network", least = RESOURCE, size = RESOURCE_SIZE, hasChart = true },
  disks = { glyph = "database", least = RESOURCE, size = RESOURCE_SIZE, hasChart = true },
  processes = { glyph = "list-details", least = { w = 6, h = 4 }, size = { w = 12, h = 7 } },
}

local M = { TILE_ROWS = 2 } -- up to this height, a resource is a tile

function M.kind(id: string): Kind
  return assert(KINDS[id], "a card without a kind")
end

-- What a card can have of its own, by the names of lib/arrangement.luau.
function M.choices(design: Design, id: string): { string }
  local choices = { "color" }

  if table.find(design.meters, id) then
    table.insert(choices, 1, "meter")
  end

  if id == "processes" then
    table.insert(choices, 1, "list")
  end

  if M.kind(id).hasChart then
    table.insert(choices, 1, "chart")
  end

  if id == "disks" then
    table.insert(choices, 1, "disk_card")
  end

  return choices
end

-- The ids of what this computer has and the settings show.
function M.present(view: views.View, ids: { string }): { string }
  local isMissing: { [string]: boolean? } = {
    graphics = view.current.graphics == nil,
    network = not view.hasNetwork,
    disks = not view.hasDisks,
  }
  local present: { string } = {}

  for _, id in ids do
    if not isMissing[id] then
      table.insert(present, id)
    end
  end

  return present
end

return table.freeze(M)
