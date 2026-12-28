--!strict
-- A resource in a large card: a graph of the last minutes, or a meter for each core.

local chart = require("../ui/chart.luau")
local disks = require("./disks.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local rate = require("./rate.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")
local views = require("./view.luau")

type Plot = { numbers: { UiNode }, body: (width: number, height: number) -> UiNode }

local CORE_WIDTH, CORE_HEIGHT = 8, 28
local MODEL = 180 -- how wide the name of a processor can be

local M = {}

local function history(role: style.Role, values: { number }): (width: number, height: number) -> UiNode
  return function(width, height)
    local points = histories.points(values, 1)
    return chart.draw({ width = width, height = height, points = points, color = style.color(role), hasGrid = true })
  end
end

local function mirrored(up: { number }, down: { number }): (width: number, height: number) -> UiNode
  return function(width, height)
    return chart.mirrored(width, height - 1, up, down, 0.5)
  end
end

local function big(share: number, role: style.Role): UiNode
  return text.value(format.percent(share), {
    fontSize = style.TYPE.title,
    fontWeight = "bold",
    color = meter.color(share, style.color(role)),
  })
end

local function cores(processor: sample.Processor, width: number, height: number): UiNode
  local nodes: { UiNode } = {}

  for i, use in processor.cores do
    nodes[i] = ui.column({ key = tostring(i), gap = style.SPACE.xs, align = "center", flexGrow = 1 }, {
      meter.tube(use, meter.color(use, style.color("processor")), CORE_WIDTH, height - CORE_HEIGHT),
      text.quiet(tostring(i - 1), { fontSize = style.TYPE.mini }),
    })
  end

  return ui.row({ key = "cores", width = width, height = height, align = "center" }, nodes)
end

local PLOTS: { [string]: ((view: views.View, room: number) -> Plot)? } = {
  processor = function(view)
    local processor = view.current.processor

    return {
      numbers = { text.quiet(format.degrees(processor.celsius)), big(processor.use, "processor") },
      body = history("processor", view.history.processor),
    }
  end,
  cores = function(view)
    local processor = view.current.processor

    return {
      numbers = {
        text.quiet(processor.model, { maxWidth = MODEL }),
        text.quiet(noctalia.tr("load", { value = format.number(processor.load, 2) })),
      },
      body = function(width: number, height: number)
        return cores(processor, width, height)
      end,
    }
  end,
  memory = function(view)
    local current = view.current.memory

    return {
      numbers = {
        text.quiet(`{format.bytes(current.usedBytes)} / {format.bytes(current.totalBytes)}`),
        big(memory.share(current.usedBytes, current.totalBytes), "memory"),
      },
      body = history("memory", view.history.memory),
    }
  end,
  graphics = function(view)
    local graphics = view.current.graphics
    local use = if graphics then graphics.use or 0 else 0
    local celsius = if graphics then graphics.celsius else nil

    return {
      numbers = { text.quiet(format.degrees(celsius)), big(use, "graphics") },
      body = history("graphics", view.history.graphics),
    }
  end,
  network = function(view)
    local network = view.current.network

    return {
      numbers = { rate.draw("received", network.received), rate.draw("sent", network.sent) },
      body = mirrored(view.history.received, view.history.sent),
    }
  end,
  disks = function(view, room)
    local current = view.current.disks
    local graph = mirrored(view.history.read, view.history.written)

    return {
      numbers = disks.rates(current, room),
      body = function(width: number, height: number)
        return ui.column({ key = "body", gap = style.SPACE.sm }, {
          graph(width, height - 2 * (disks.lineHeight() + style.SPACE.sm)),
          disks.about(current, width),
          disks.line(current.mounts[1], width),
        })
      end,
    }
  end,
}

-- What a card needs besides its graph.
function M.chrome(): number
  return 2 * style.GAP.card + title.height() + style.GAP.block
end

function M.draw(id: string, view: views.View, width: number, height: number): UiNode
  local describe = assert(PLOTS[id], "a card without a graph")
  local inner = layout.inside(width)
  local plot = describe(view, inner)

  return style.card({ key = id, width = width, height = height }, {
    title.draw(noctalia.tr(id), plot.numbers, inner),
    plot.body(inner, height - M.chrome()),
  })
end

return table.freeze(M)
