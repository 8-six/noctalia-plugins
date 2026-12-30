--!strict
-- The apps that use the most of the processor or of the memory.

local appicon = require("./appicon.luau")
local client = require("../lib/client.luau")
local format = require("../lib/format.luau")
local label = require("../shared/label.luau")
local rows = require("../lib/rows.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local HEIGHT, ICON = 24, 18
local MEMORY_CELL, CPU_CELL = 76, 48
local BESIDE = 60 -- the icon and the gaps

-- Two cards show them and a card being arranged is drawn at every frame, but only a new sample changes them.
local known: { view: views.View?, apps: { rows.Row } } = { view = nil, apps = {} }

local M = {}

local function appsOf(view: views.View): { rows.Row }
  if known.view ~= view then
    known = { view = view, apps = rows.byApp(client.processes()) }
  end

  return known.apps
end

local function line(row: rows.Row, icon: string?, width: number): UiNode
  return ui.row({ key = row.id, height = style.text(HEIGHT), gap = style.SPACE.sm, align = "center" }, {
    appicon.draw(icon, ICON),
    label.value(row.name, { maxWidth = width - MEMORY_CELL - CPU_CELL - BESIDE }),
    ui.spacer({ flexGrow = 1 }),
    label.cell(style.text(MEMORY_CELL), "end", label.quiet(format.bytes(row.memory))),
    label.cell(style.text(CPU_CELL), "end", label.value(format.percent(row.cpu, 1))),
  })
end

function M.draw(view: views.View, by: "cpu" | "memory", count: number, width: number): UiNode
  local busiest = rows.sorted(appsOf(view), by, true)
  local list: { UiNode } = {}

  if #busiest == 0 then
    list[1] = label.quiet(noctalia.tr("list.reading"))
  end

  for i = 1, math.min(#busiest, count) do
    list[i] = line(busiest[i], view.icons[busiest[i].app], width)
  end

  return ui.column({ key = "list", gap = style.SPACE.xs }, list)
end

return table.freeze(M)
