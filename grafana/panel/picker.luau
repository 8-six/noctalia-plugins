--!strict
-- Choices that several forms share.

local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local timerange = require("../lib/timerange.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel

local RANGES = table.freeze({ "now-1h", "now-6h", "now-24h", "now-7d", "now-30d", "now-90d" })

local M = {
  CUSTOM = "custom",
  TYPES = table.freeze({ "timeseries", "barchart", "stat", "gauge", "bargauge", "piechart", "table" }),
  GLYPHS = table.freeze({
    timeseries = "chart-line",
    barchart = "chart-bar",
    stat = "number-123",
    gauge = "gauge",
    bargauge = "align-left",
    piechart = "chart-donut",
    table = "table",
    text = "file-text",
  }) :: { [string]: string? },
}

function M.types(selected: string, onPick: (string) -> (), width: number): UiNode
  local options: { kit.Option } = {}

  for i, kind in M.TYPES do
    options[i] = { value = kind, label = noctalia.tr(`type.{kind}`), glyph = M.GLYPHS[kind] }
  end

  return kit.tiles("type", options, selected, onPick, width)
end

function M.isPreset(from: string?, to: string?): boolean
  return (to == nil or to == "now") and table.find(RANGES, from or "") ~= nil
end

local function rangeOptions(hasCustom: boolean): { kit.Option }
  local options: { kit.Option } = {}

  for i, from in RANGES do
    options[i] = { value = from, label = timerange.shortLabel(from, "now") }
  end

  if hasCustom then
    table.insert(options, { value = M.CUSTOM, label = noctalia.tr("edit.range_custom") })
  end

  return options
end

function M.ranges(selected: string?, onPick: (string) -> (), width: number): UiNode
  return kit.choice("range", rangeOptions(true), selected, onPick, width)
end

-- As narrow as the names allow, for a row with more in it.
function M.rangeStrip(selected: string?, hasCustom: boolean, onPick: (string) -> (), width: number): UiNode
  return kit.choices("range", rangeOptions(hasCustom), function(value)
    return value == selected
  end, onPick, width)
end

-- The same ranges in the room of one field.
function M.rangeSelect(selected: string, onPick: (string) -> ()): UiNode
  return kit.select("range", rangeOptions(false), selected, "", onPick)
end

function M.connections(self: Panel, selected: string?, onPick: (string) -> ()): UiNode
  local options: { kit.Option } = {}

  local known: { types.Connection } = if self.config then self.config.connections else {}

  for i, connection in known do
    local option: kit.Option = { value = connection.id, label = connection.name }
    options[i] = option
  end

  return kit.select("connection", options, selected, noctalia.tr("add.pick_conn"), onPick)
end

return table.freeze(M)
