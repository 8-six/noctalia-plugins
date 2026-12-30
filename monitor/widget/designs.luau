--!strict
-- The designs of the bar widget. Each draws the same resources, side by side.

local format = require("../lib/format.luau")
local label = require("../shared/label.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")

export type Design = "blocks" | "tubes" | "underline"

type Resource = { key: string, glyph: string, share: number, color: UiColor }

local SPACE, GAP = style.SPACE, style.GAP
local ICON = 15
local BLOCKS, BLOCKS_WIDTH, BLOCK_HEIGHT = 6, 40, 10
local TUBE_WIDTH, TUBE_HEIGHT, TUBE_GAP = 6, 24, 5
local UNDERLINE_WIDTH, UNDERLINE_HEIGHT, UNDERLINE_ICON = 26, 4, 16

local M = {}

local function resources(current: sample.Sample): { Resource }
  local used = memory.share(current.memory.usedBytes, current.memory.totalBytes)
  local list: { Resource } = {
    { key = "processor", glyph = "cpu", share = current.processor.use, color = style.color("processor") },
    { key = "memory", glyph = "stack-2", share = used, color = style.color("memory") },
  }

  if current.graphics then
    table.insert(list, {
      key = "graphics",
      glyph = "device-desktop",
      share = current.graphics.use or 0,
      color = style.color("disks"),
    })
  end

  return list
end

local function icon(resource: Resource, size: number): UiNode
  return ui.glyph({ name = resource.glyph, size = size, color = "on_surface_variant" })
end

local function blocks(resource: Resource): UiNode
  local color = meter.color(resource.share, resource.color)

  return ui.row({ key = resource.key, gap = GAP.icon, align = "center" }, {
    icon(resource, ICON),
    meter.level(BLOCKS, BLOCKS_WIDTH, BLOCK_HEIGHT, { { share = resource.share, color = color } }),
  })
end

local function tube(resource: Resource): UiNode
  return ui.row({ key = resource.key, gap = TUBE_GAP, align = "center" }, {
    icon(resource, ICON),
    meter.tube(resource.share, meter.color(resource.share, resource.color), TUBE_WIDTH, TUBE_HEIGHT),
  })
end

local function underline(resource: Resource): UiNode
  return ui.column({ key = resource.key, width = UNDERLINE_WIDTH, gap = SPACE.xs, align = "center" }, {
    icon(resource, UNDERLINE_ICON),
    meter.bar(resource.share, meter.color(resource.share, resource.color), UNDERLINE_WIDTH, UNDERLINE_HEIGHT),
  })
end

local function percent(resource: Resource): UiNode
  return ui.column({ key = resource.key, gap = GAP.mark, align = "center" }, {
    icon(resource, ICON),
    label.value(format.percent(resource.share), {
      fontSize = style.TYPE.mini,
      color = meter.color(resource.share, "on_surface"),
    }),
  })
end

local function each(list: { Resource }, draw: (resource: Resource) -> UiNode): { UiNode }
  local nodes: { UiNode } = {}

  for i, resource in list do
    nodes[i] = draw(resource)
  end

  return nodes
end

function M.draw(design: Design, current: sample.Sample): UiNode
  local list = resources(current)

  if design == "tubes" then
    return ui.row({ key = design, gap = GAP.card, align = "center" }, each(list, tube))
  elseif design == "underline" then
    return ui.row({ key = design, gap = GAP.block, align = "center" }, each(list, underline))
  end

  return ui.row({ key = design, gap = GAP.card, align = "center" }, each(list, blocks))
end

-- A bar at the side has no width for the designs, so it has the numbers.
function M.drawVertical(current: sample.Sample): UiNode
  return ui.column({ key = "vertical", gap = SPACE.sm, align = "center" }, each(resources(current), percent))
end

return table.freeze(M)
