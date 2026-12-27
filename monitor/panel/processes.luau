--!strict
-- The card with the list: the filter above it, and what to do with the picked row below.

local appicon = require("./appicon.luau")
local client = require("../lib/client.luau")
local format = require("../lib/format.luau")
local layout = require("./layout.luau")
local list = require("./list.luau")
local sample = require("../lib/sample.luau")
local selections = require("./selection.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local SPACE, GAP, CONTROL = style.SPACE, style.GAP, style.CONTROL
local FILTER_WIDTH, FILTER_PART = 260, 0.45 -- the part is of a narrow card
local LOAD_LEAST = 560 -- width of a card with room for it
local ICON = 18

local M = {}

local function toolbar(self: selections.Selection, current: sample.Sample, width: number): UiNode
  local load = noctalia.tr("load", { value = format.number(current.processor.load, 2) })

  return ui.row({ key = "toolbar", gap = GAP.block, height = CONTROL.md, align = "center" }, {
    ui.row({ key = "filter", width = math.min(FILTER_WIDTH, width * FILTER_PART) }, {
      ui.input({
        key = `opening{self.opening}`, -- an input owns its text, so a new one starts empty
        flexGrow = 1,
        controlSize = "sm",
        fontSize = style.TYPE.caption,
        placeholder = noctalia.tr("filter"),
        onChange = function(query)
          selections.search(self, query)
        end,
      }),
    }),
    ui.spacer({ flexGrow = 1 }),
    if width >= LOAD_LEAST then text.quiet(load) else ui.spacer({}),
    ui.segmented({
      key = "kinds",
      options = {
        { label = noctalia.tr("apps"), value = "apps" },
        { label = noctalia.tr("processes"), value = "processes" },
      },
      selectedIndex = if self.isByApp then 0 else 1,
      onChange = function(_, value)
        selections.showApps(self, value == "apps")
      end,
    }),
  })
end

local function bottom(children: { UiNode }): UiNode
  return ui.row({
    key = "bottom",
    height = CONTROL.sm,
    gap = SPACE.sm,
    paddingH = SPACE.xs,
    align = "center",
  }, children)
end

local function button(
  self: selections.Selection,
  key: string,
  variant: "ghost" | "destructive",
  signal: client.Signal
): UiNode
  return ui.button({
    key = key,
    text = noctalia.tr(`finish.{key}`),
    tooltip = noctalia.tr(`finish.{key}_hint`),
    variant = variant,
    controlSize = "sm",
    fontSize = style.TYPE.caption,
    onClick = function()
      selections.finish(self, signal)
    end,
  })
end

local function actions(self: selections.Selection, icons: { [string]: string? }, snapshot: sample.Snapshot): UiNode
  local row = selections.current(self)

  if row == nil then
    local totals = { processes = snapshot.processCount, threads = snapshot.threadCount }

    return bottom({ text.quiet(noctalia.tr("totals", totals), { key = "totals" }) })
  end

  local detail =
    text.quiet(if row.pid then `PID {row.pid}` else noctalia.trp("process_count", #row.processes), { key = "detail" })

  if self.confirming == row.id then
    detail = text.value(noctalia.tr("finish.again"), { key = "again", color = "error", fontWeight = "medium" })
  end

  return bottom({
    appicon.draw(icons[row.app], ICON),
    text.value(row.name, { key = "name", fontWeight = "semibold" }),
    detail,
    ui.spacer({ flexGrow = 1 }),
    button(self, "force", "ghost", "KILL"),
    button(self, "ask", "destructive", "TERM"),
  })
end

function M.draw(self: selections.Selection, view: views.View, width: number, height: number): UiNode
  selections.refresh(self)
  local listHeight = layout.inside(height) - CONTROL.md - CONTROL.sm - 2 * SPACE.sm

  return style.card({ key = "processes", width = width, height = height, gap = SPACE.sm }, {
    toolbar(self, view.current, layout.inside(width)),
    list.draw(self, view.icons, layout.inside(width), listHeight),
    actions(self, view.icons, view.snapshot),
  })
end

return table.freeze(M)
