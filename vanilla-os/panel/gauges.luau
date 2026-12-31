--!strict
-- Design "gauges": one large number for the step under way, a tile for each thing that can be measured, and the log on
-- a page of its own.

local console = require("./console.luau")
local label = require("../shared/label.luau")
local link = require("./link.luau")
local progress = require("../lib/progress.luau")
local snapshot = require("../lib/snapshot.luau")
local stages = require("./stages.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

type Fact = { key: string, name: string, value: string }

local LARGE = 30
local LARGE_WIDTH = 92
local BAR = 8
local COLUMNS = 2
local PADDING = 10

local M = {}

local function fact(key: string, value: string?): Fact
  return { key = key, name = noctalia.tr(`fact.{key}`), value = value or "–" }
end

local function facts(view: stages.View): { Fact }
  local download, copy = view.system.download, view.system.copy
  local time = fact("time", stages.time(view, view.system.step))

  if not snapshot.isBusy(view.phase) then
    local list: { Fact } = {}

    for step in progress.STEPS do
      local value = stages.time(view, step)
      list[step] = { key = `step{step}`, name = stages.name(view, step), value = if value ~= "" then value else "–" }
    end

    return list
  elseif download then
    return {
      fact(
        "downloaded",
        noctalia.tr("progress.bytes", { done = text.bytes(download.bytes), total = text.bytes(download.total) })
      ),
      fact("average", stages.speed(view)),
      fact("layers", noctalia.tr("fact.of", { done = download.ended, total = download.layers })),
      time,
    }
  elseif copy then
    return {
      fact("files", noctalia.tr("fact.of", { done = text.count(copy.files), total = text.count(copy.total) })),
      time,
    }
  end

  return { time }
end

local function tile(shown: Fact, width: number): UiNode
  local room = width - 2 * PADDING

  return ui.column({
    key = shown.key,
    width = width,
    padding = PADDING,
    gap = style.GAP.mark,
    radius = style.softened(style.RADIUS.md),
    fill = style.TRACK,
    align = "start",
  }, {
    label.quiet(shown.name, { key = "name", maxWidth = room }),
    label.value(shown.value, { key = "value", fontWeight = "semibold", maxWidth = room }),
  })
end

local function tiles(view: stages.View): UiNode
  local list = facts(view)
  local columns = if style.isTextLarge() then 1 else math.min(COLUMNS, #list)
  local width = (view.width - (columns - 1) * style.GAP.icon) / columns
  local rows: { UiNode } = {}

  for first = 1, #list, columns do
    local children: { UiNode } = {}

    for i = first, math.min(first + columns - 1, #list) do
      table.insert(children, tile(list[i], width))
    end

    table.insert(rows, ui.row({ key = `row{first}`, gap = style.GAP.icon }, children))
  end

  return ui.column({ key = "facts", gap = style.GAP.icon }, rows)
end

local function headline(view: stages.View): UiNode
  local percent = stages.percent(view)
  local taken = if percent then style.text(LARGE_WIDTH) else 0
  local room = view.width - taken
  local words = ui.column({ key = "words", width = room, gap = style.GAP.mark, justify = "center" }, {
    label.value(stages.name(view, view.system.step), { key = "name", fontWeight = "semibold", maxWidth = room }),
    label.quiet(stages.stepOf(view), { key = "step", maxWidth = room }),
  })
  local children = { words }

  if percent then
    local large =
      label.value(percent, { key = "percent", fontSize = LARGE, fontWeight = "bold", color = stages.color(view) })
    table.insert(children, 1, label.cell(taken, "start", large))
  end

  return ui.row({ key = "headline", align = "center" }, children)
end

function M.draw(view: stages.View): { UiNode }
  local nodes: { UiNode } = {}

  if view.phase ~= "ready" then
    table.insert(nodes, headline(view))
  end

  table.insert(nodes, stages.segments(view, view.width, BAR))
  table.insert(nodes, tiles(view))

  if view.system.activity then
    table.insert(nodes, console.line("activity", { time = nil, text = view.system.activity }, view.width, 1))
  end

  table.insert(nodes, link.below("log", noctalia.tr("log.show"), view.onLog))

  return nodes
end

return table.freeze(M)
