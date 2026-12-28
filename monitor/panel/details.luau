--!strict
-- One process or app in place of the list: what it has used since the panel opened, and what it is.

local appicon = require("./appicon.luau")
local chart = require("../ui/chart.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local rows = require("../lib/rows.luau")
local selections = require("./selection.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")
local toolbar = require("../shared/toolbar.luau")
local trails = require("../lib/trail.luau")

type Row = rows.Row

local SPACE, GAP, CONTROL = style.SPACE, style.GAP, style.CONTROL
local ICON, NAME_PART = 24, 0.45 -- the part is of the page
local FACT_HEIGHT, FACT_LABEL = 34, 110
local CHART_PART, CHART_LEAST, CHART_MOST = 0.3, 48, 130 -- the part is of the page
local HEADROOM = 1.25 -- above the highest value of a graph
local LEAST_CPU, LEAST_MEMORY = 0.01, 1024 * 1024 -- at the top of a graph

local M = {}

-- `buttons` are Force and End, which the list has too.
function M.toolbar(
  self: selections.Selection,
  row: Row,
  icons: { [string]: string? },
  width: number,
  buttons: { UiNode }
): UiNode
  local children = {
    toolbar.button("back", "arrow-left", noctalia.tr("setup.back"), function()
      selections.details(self, nil)
    end),
    appicon.draw(icons[row.app], ICON),
    text.value(row.name, {
      key = "name",
      fontSize = style.TYPE.title,
      fontWeight = "bold",
      maxWidth = width * NAME_PART,
    }),
    ui.spacer({ flexGrow = 1 }),
  }
  table.move(buttons, 1, #buttons, #children + 1, children)

  return ui.row({ key = "page", width = width, height = CONTROL.md, gap = SPACE.sm, align = "center" }, children)
end

local function graph(
  role: "processor" | "memory",
  value: string,
  values: { number },
  least: number,
  width: number,
  height: number
): UiNode
  local highest = least

  for _, one in values do
    highest = math.max(highest, one)
  end

  return ui.column({ key = role, width = width, gap = SPACE.sm }, {
    title.draw(noctalia.tr(role), { text.value(value, { fontWeight = "bold" }) }, width),
    chart.draw({
      width = width,
      height = height,
      points = histories.points(values, highest * HEADROOM),
      color = style.color(role),
      hasGrid = true,
      isRate = true,
    }),
  })
end

local function facts(row: Row, width: number): { UiNode }
  local pairsOf: { { key: string, value: string } } = {
    { key = "column.user", value = row.user },
    { key = "column.threads", value = tostring(row.threads) },
  }

  if row.pid then
    table.insert(pairsOf, 1, { key = "column.pid", value = tostring(row.pid) })
    table.insert(pairsOf, { key = "list.command", value = row.command or "" })
  else
    table.insert(pairsOf, 1, { key = "processes", value = tostring(#row.processes) })
  end

  local nodes: { UiNode } = {}

  for _, fact in pairsOf do
    if #nodes > 0 then
      table.insert(nodes, ui.box({ key = `line:{fact.key}`, width = width, height = 1, fill = style.TRACK }))
    end

    local room = width - style.text(FACT_LABEL) - 2 * SPACE.sm
    table.insert(
      nodes,
      ui.row({
        key = fact.key,
        width = width,
        height = style.text(FACT_HEIGHT),
        paddingH = SPACE.sm,
        align = "center",
        tooltip = fact.value,
      }, {
        text.quiet(noctalia.tr(fact.key), { key = "label" }),
        ui.spacer({ flexGrow = 1 }),
        text.value(fact.value, { key = "value", maxWidth = room }),
      })
    )
  end

  return nodes
end

function M.draw(self: selections.Selection, row: Row, width: number, height: number): UiNode
  local use = trails.sum(self.trail, row.processes)
  local graphWidth = (width - GAP.group) / 2
  local graphHeight = math.clamp(height * CHART_PART, CHART_LEAST, style.text(CHART_MOST))
  local factsHeight = height - graphHeight - title.height() - SPACE.sm - GAP.block

  return ui.column({ key = "details", width = width, height = height, gap = GAP.block, clip = true }, {
    ui.row({ key = "graphs", width = width, gap = GAP.group }, {
      graph("processor", format.percent(row.cpu, 1), use.cpu, LEAST_CPU, graphWidth, graphHeight),
      graph("memory", format.bytes(row.memory), use.memory, LEAST_MEMORY, graphWidth, graphHeight),
    }),
    ui.scroll({ key = "facts", height = factsHeight }, facts(row, width - 2 * SPACE.xs)),
  })
end

return table.freeze(M)
