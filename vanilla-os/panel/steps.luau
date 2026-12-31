--!strict
-- Design "steps": what an update does from the start to the end, with the time of each step and, under the one under
-- way, how far it is and the last line of the log.

local console = require("./console.luau")
local label = require("../shared/label.luau")
local link = require("./link.luau")
local progress = require("../lib/progress.luau")
local snapshot = require("../lib/snapshot.luau")
local spinner = require("./spinner.luau")
local stages = require("./stages.luau")
local style = require("../ui/style.luau")

local MARK, GLYPH = 18, 16
local BAR = 6
local TIME_WIDTH = 74
local LOG_ROWS = 9
local INDENT = MARK + style.GAP.block

local M = {}

local GLYPHS: { [stages.Mark]: { name: string, color: string }? } = {
  done = { name = "circle-check", color = "primary" },
  failed = { name = "alert-triangle", color = "error" },
  waiting = { name = "circle", color = "on_surface_variant/0.5" },
}

local function sign(view: stages.View, mark: stages.Mark): UiNode
  local glyph = GLYPHS[mark]

  if glyph == nil then
    return spinner.draw(view.state, MARK)
  end

  local color = if mark == "done" then stages.color(view) else glyph.color

  return ui.column({ key = "mark", width = MARK, height = MARK, align = "center", justify = "center" }, {
    ui.glyph({
      name = glyph.name,
      size = GLYPH,
      color = if view.phase == "failed" and mark == "done" then "on_surface_variant" else color,
    }),
  })
end

local function step(view: stages.View, index: number): UiNode
  local mark = stages.mark(view, index)
  local isNow = mark == "running" or mark == "failed"
  local timeWidth = style.text(TIME_WIDTH)

  return ui.row({ key = `step{index}`, width = view.width, gap = style.GAP.block, align = "center" }, {
    sign(view, mark),
    label.value(stages.name(view, index), {
      key = "name",
      flexGrow = 1,
      color = if isNow or mark == "done" then "on_surface" else "on_surface_variant",
      fontWeight = if isNow then "semibold" else "normal",
      maxWidth = view.width - INDENT - timeWidth - style.GAP.block,
    }),
    label.cell(timeWidth, "end", label.quiet(stages.time(view, index), { key = "time" })),
  })
end

-- What is known of the step under way, in line with its name.
local function now(view: stages.View): UiNode?
  local width = view.width - INDENT
  local last = view.system.lines[#view.system.lines]
  local children: { UiNode } = {}

  if snapshot.isBusy(view.phase) then
    table.insert(children, stages.meter(view, width, BAR) :: any)
    table.insert(children, stages.numbersLine(view, width) :: any)
  end

  if last and not view.isLogOpen and view.phase ~= "ready" then
    local text = view.system.activity or last.text
    table.insert(children, console.line("last", { time = nil, text = text }, width, 2))
  end

  if #children == 0 then
    return nil
  end

  return ui.row({ key = "now" }, {
    ui.box({ key = "indent", width = INDENT, height = 1 }),
    ui.column({ key = "about", width = width, gap = style.GAP.icon, align = "start" }, children),
  })
end

function M.draw(view: stages.View): { UiNode }
  local children: { UiNode } = {}

  for index in progress.STEPS do
    table.insert(children, step(view, index))

    if index == view.system.step then
      table.insert(children, now(view) :: any)
    end
  end

  local nodes = { ui.column({ key = "steps", gap = style.GAP.icon, align = "start" }, children) }

  if view.isLogOpen then
    table.insert(nodes, console.draw("log", view.system.lines, view.width, LOG_ROWS))
  end

  table.insert(nodes, link.below("log", noctalia.tr(if view.isLogOpen then "log.hide" else "log.show"), view.onLog))

  return nodes
end

return table.freeze(M)
