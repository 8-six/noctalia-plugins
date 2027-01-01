--!strict
-- Draws the resources of the bar widget, as its settings ask: an icon, a meter on one of its sides, and a number.

local format = require("../lib/format.luau")
local label = require("../shared/label.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local options = require("./options.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")

type Gauge = { glyph: string, share: number, color: UiColor }

local GAP = style.GAP
local NUMBER_WIDTH = 30 -- of "100%", so that the bar does not move with the number
local TIGHT = 1
local BLOCK_RADIUS = 1.5 -- as the blocks of the panels

local M = {}

local GAUGES: { [options.Resource]: (current: sample.Sample) -> Gauge? } = {
  processor = function(current)
    return { glyph = "cpu", share = current.processor.use, color = style.color("processor") }
  end,
  memory = function(current)
    local share = memory.share(current.memory.usedBytes, current.memory.totalBytes)
    return { glyph = "stack-2", share = share, color = style.color("memory") }
  end,
  graphics = function(current)
    local graphics = current.graphics
    return if graphics
      then { glyph = "device-desktop", share = graphics.use or 0, color = style.color("disks") }
      else nil
  end,
  disk = function(current)
    local mount = current.disks.mounts[1]
    return if mount
      then { glyph = "database", share = memory.share(mount.usedBytes, mount.totalBytes), color = style.color("disks") }
      else nil
  end,
}

local function blocks(own: options.Options, share: number, color: UiColor): UiNode
  local lit = options.lit(share, own.count)
  local width = if own.isUpright then own.thickness else own.length
  local height = if own.isUpright then own.length else own.thickness
  local radius = math.min(style.softened(BLOCK_RADIUS), width / 2, height / 2)
  local nodes: { UiNode } = {}

  for i = 1, own.count do
    local place = if own.isUpright then own.count + 1 - i else i
    nodes[i] = ui.box({
      key = `block{i}`,
      width = width,
      height = height,
      radius = radius,
      fill = if place <= lit then color else style.TRACK,
    })
  end

  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if own.isUpright then ui.column else ui.row

  return box({ key = "blocks", gap = own.gap, align = "center" }, nodes)
end

local function gauge(own: options.Options, share: number, color: UiColor): UiNode
  if own.design == "blocks" then
    return blocks(own, share, color)
  elseif own.isUpright then
    return meter.tube(share, color, own.thickness, own.length)
  end

  return meter.bar(share, color, own.length, own.thickness)
end

local function number(own: options.Options, share: number, isVertical: boolean): UiNode
  return ui.row({
    key = "number",
    minWidth = if isVertical then nil else style.text(NUMBER_WIDTH),
    justify = if own.position == "left" then "end" else "start",
    align = "center",
  }, {
    label.value(format.percent(share), {
      fontSize = if isVertical then style.TYPE.mini else style.TYPE.caption,
      color = meter.color(share, "on_surface"),
    }),
  })
end

-- The icon and the meter, which stay together.
local function mark(own: options.Options, found: Gauge): { UiNode }
  local children: { UiNode } = {}

  if own.hasIcon then
    table.insert(
      children,
      ui.glyph({
        key = "icon",
        name = found.glyph,
        size = own.iconSize,
        color = "on_surface_variant",
      })
    )
  end

  if own.design ~= "number" then
    local isFirst = own.position == "left" or own.position == "above"
    local node = gauge(own, found.share, meter.color(found.share, found.color))
    table.insert(children, if isFirst then 1 else #children + 1, node)
  end

  return children
end

local function draw(own: options.Options, key: string, found: Gauge, isVertical: boolean): UiNode
  local isBeside = own.position == "right" or own.position == "left"
  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if isBeside then ui.row else ui.column
  local children: { UiNode } = {}
  local marks = mark(own, found)

  if #marks > 0 then
    -- Across the bar there is little room, and an icon already has some around it.
    local gap = if isBeside == isVertical then TIGHT elseif isVertical then GAP.mark else GAP.icon
    table.insert(children, box({ key = "mark", gap = gap, align = "center" }, marks))
  end

  if own.hasNumber then
    local isFirst = own.position == "left" and not isVertical
    table.insert(children, if isFirst then 1 else #children + 1, number(own, found.share, isVertical))
  end

  local outer: (UiFlexProps?, { UiNode }?) -> UiNode = if isVertical then ui.column else ui.row

  return outer({ key = key, gap = if isVertical then GAP.mark else GAP.icon, align = "center" }, children)
end

-- nil without anything to show.
function M.draw(own: options.Options, current: sample.Sample, isVertical: boolean): UiNode?
  local nodes: { UiNode } = {}

  for _, resource in own.resources do
    local found = GAUGES[resource](current)

    if found then
      table.insert(nodes, draw(own, resource, found, isVertical))
    end
  end

  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if isVertical then ui.column else ui.row

  return if #nodes > 0 then box({ key = "status", gap = own.spacing, align = "center" }, nodes) else nil
end

return table.freeze(M)
