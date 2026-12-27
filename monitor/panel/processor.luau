--!strict
-- The card of the processor: its history and each of its cores.

local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local meter = require("../ui/meter.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")

local SPACE, GAP = style.SPACE, style.GAP
local CORES_WIDTH = 420
local CORE_HEIGHT = 23
local CORE_NUMBER, CORE_PERCENT = 16, 32
local BLOCK_PITCH, BLOCK_HEIGHT = 9, 10
local CHART_MIN = 132
local GRID_STEPS = 4
local LINE_WIDTH, AREA = 2, 0.16
local GIGA = 1000

local M = {}

local function columnCount(cores: number): number
  if cores > 32 then
    return 4
  end

  return if cores > 8 then 2 else 1
end

-- The grid and the graph are siblings, each moved back over the first: there is no container that stacks.
local function chart(points: { number }, width: number, height: number): UiNode
  local layers: { UiNode } = {}

  for step = 0, GRID_STEPS do
    local isFloor = step == GRID_STEPS

    table.insert(
      layers,
      ui.box({
        key = `grid{step}`,
        width = width,
        height = 1,
        fill = if isFloor then "outline_variant/0.9" else "outline_variant/0.4",
        translateX = -#layers * width,
        translateY = math.round((height - 1) * step / GRID_STEPS),
      })
    )
  end

  table.insert(
    layers,
    ui.graph({
      key = "graph",
      width = width,
      height = height,
      values = points,
      color = "primary",
      lineWidth = LINE_WIDTH,
      fillOpacity = AREA,
      translateX = -#layers * width,
    })
  )

  return ui.row({ key = "chart", width = width, height = height, align = "start", clip = true }, layers)
end

local function core(index: number, use: number, width: number): UiNode
  local number, percent = style.text(CORE_NUMBER), style.text(CORE_PERCENT)
  local room = width - number - percent - 2 * SPACE.sm

  return ui.row({ key = tostring(index), height = style.text(CORE_HEIGHT), gap = SPACE.sm, align = "center" }, {
    text.cell(number, "end", text.quiet(tostring(index - 1), { fontSize = style.TYPE.mini })),
    meter.blocks(room // BLOCK_PITCH, room, BLOCK_HEIGHT, { { share = use, color = meter.color(use, "primary") } }),
    text.cell(percent, "end", text.value(format.percent(use), { fontSize = style.DENSE })),
  })
end

local function coreColumns(cores: { number }, columns: number, rows: number): UiNode
  local width = (CORES_WIDTH - (columns - 1) * SPACE.lg) / columns
  local nodes: { UiNode } = {}

  for column = 1, columns do
    local lines: { UiNode } = {}

    for index = (column - 1) * rows + 1, math.min(column * rows, #cores) do
      table.insert(lines, core(index, cores[index], width))
    end

    nodes[column] = ui.column({ key = `column{column}`, width = width }, lines)
  end

  return ui.row({ key = "cores", gap = SPACE.lg, align = "start" }, nodes)
end

function M.draw(processor: sample.Processor, history: histories.History): UiNode
  local columns = columnCount(#processor.cores)
  local rows = math.ceil(#processor.cores / columns)
  local width = layout.inside(layout.WIDTH) - CORES_WIDTH - GAP.group
  local height = math.max(rows * style.text(CORE_HEIGHT), CHART_MIN)
  local megahertz = processor.megahertz

  return style.card({ key = "processor" }, {
    title.draw(noctalia.tr("processor"), {
      text.quiet(processor.model),
      text.quiet(if megahertz then `{format.number(megahertz / GIGA, 1)} GHz` else ""),
      text.quiet(format.degrees(processor.celsius)),
      text.value(format.percent(processor.use), {
        fontSize = style.TYPE.title,
        fontWeight = "bold",
        color = meter.color(processor.use, "primary"),
      }),
    }),
    ui.row({ key = "body", gap = GAP.group, align = "start" }, {
      chart(histories.points(history.processor, 1), width, height),
      coreColumns(processor.cores, columns, rows),
    }),
  })
end

return table.freeze(M)
