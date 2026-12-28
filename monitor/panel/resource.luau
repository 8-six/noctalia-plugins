--!strict
-- The details of a resource in place of the cards: its graph, large, and what the card has no room for.

local busiest = require("./busiest.luau")
local disks = require("./disks.luau")
local facts = require("./facts.luau")
local format = require("../lib/format.luau")
local layout = require("./layout.luau")
local plot = require("./plot.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local title = require("./title.luau")
local views = require("./view.luau")

type Fact = facts.Fact
type Details = {
  facts: { Fact },
  busiest: ("cpu" | "memory")?, -- the apps beside the facts
  cards: ((width: number) -> { UiNode })?, -- between the graph and the facts
}

local GRAPH_HEIGHT, CORES_HEIGHT = 200, 110
local FACT_HEIGHT = 30
local APPS = 7
local GIGA = 1000

local M = {}

-- Without a value there is no sensor, and no line.
local function add(list: { Fact }, name: string, value: string?)
  if value and value ~= "" then
    table.insert(list, { name = noctalia.tr(`facts.{name}`), value = value })
  end
end

local function highest(values: { number }): number
  local most = 0

  for _, value in values do
    most = math.max(most, value)
  end

  return most
end

local function degrees(celsius: number?): string?
  return if celsius then format.degrees(celsius) else nil
end

local function ofTotal(used: number, total: number): string
  return noctalia.tr("used_of", { used = format.bytes(used), total = format.bytes(total) })
end

local function processor(view: views.View): Details
  local current, list = view.current.processor, {} :: { Fact }
  local megahertz = current.megahertz
  add(list, "model", current.model)
  add(list, "cores", tostring(#current.cores))
  add(list, "speed", if megahertz then `{format.number(megahertz / GIGA, 1)} GHz` else nil)
  add(list, "temperature", degrees(current.celsius))
  add(list, "peak", format.percent(highest(view.history.processor)))
  add(list, "load", format.number(current.load, 2))
  add(list, "processes", tostring(view.snapshot.processCount))
  add(list, "threads", tostring(view.snapshot.threadCount))

  return {
    facts = list,
    busiest = "cpu",
    cards = function(width: number)
      return { plot.draw("cores", view, width, plot.chrome() + style.text(CORES_HEIGHT)) }
    end,
  }
end

local function memory(view: views.View): Details
  local current, list = view.current.memory, {} :: { Fact }
  add(list, "total", format.bytes(current.totalBytes))
  add(list, "in_use", format.bytes(current.usedBytes))
  add(list, "available", format.bytes(current.totalBytes - current.usedBytes))
  add(list, "cache", format.bytes(current.cacheBytes))
  add(list, "peak", format.percent(highest(view.history.memory)))

  if current.swapTotalBytes > 0 then
    add(list, "swap", ofTotal(current.swapUsedBytes, current.swapTotalBytes))
  end

  return { facts = list, busiest = "memory" }
end

local function graphics(view: views.View): Details
  local current, list = view.current.graphics or {} :: sample.Graphics, {} :: { Fact }
  local total = current.totalBytes
  add(list, "peak", format.percent(highest(view.history.graphics)))
  add(list, "temperature", degrees(current.celsius))
  add(list, "video_memory", if total then ofTotal(current.usedBytes or 0, total) else nil)
  add(list, "available", if total then format.bytes(total - (current.usedBytes or 0)) else nil)

  return { facts = list }
end

local function network(view: views.View): Details
  local link, list = view.current.network.link, {} :: { Fact }

  if link then
    add(list, "interface", link.interface)
    add(list, "address", link.address)
    add(list, "link", if link.megabits then `{link.megabits} Mb/s` else nil)
    add(list, "received_total", format.bytes(link.receivedBytes))
    add(list, "sent_total", format.bytes(link.sentBytes))
  end

  add(list, "peak_received", format.rate(highest(view.history.received)))
  add(list, "peak_sent", format.rate(highest(view.history.sent)))

  return { facts = list }
end

local function disk(view: views.View): Details
  local current, list = view.current.disks, {} :: { Fact }
  local main = current.mounts[1]
  add(list, "model", current.model)
  add(list, "mounted", main.path)
  add(list, "filesystem", main.filesystem)
  add(list, "available", format.bytes(main.totalBytes - main.usedBytes))
  add(list, "active", format.percent(current.activity))
  add(list, "temperature", degrees(current.celsius))
  add(list, "peak_read", format.rate(highest(view.history.read)))
  add(list, "peak_written", format.rate(highest(view.history.written)))

  return {
    facts = list,
    cards = function(width: number)
      return if #current.mounts > 1 then { disks.others(current, width) } else {}
    end,
  }
end

local DETAILS: { [string]: ((view: views.View) -> Details)? } = {
  processor = processor,
  cores = processor,
  memory = memory,
  graphics = graphics,
  network = network,
  disks = disk,
}

-- As many lines in both halves of a card, or in the card and in the list beside it.
local function columns(view: views.View, details: Details, width: number): UiNode
  local list, by = details.facts, details.busiest
  local lines = math.ceil(#list / (if by then 1 else 2))
  local height = 2 * style.GAP.card + lines * (style.text(FACT_HEIGHT) + 1) - 1

  if by then
    local half = (width - layout.GAP) / 2
    local inner = layout.inside(half)

    return ui.row({ key = "facts", gap = layout.GAP }, {
      style.card({ key = "own", width = half, height = height, gap = 0 }, facts.draw(list, inner, FACT_HEIGHT)),
      style.card({ key = "apps", width = half, height = height }, {
        title.draw(noctalia.tr("apps"), {}),
        busiest.draw(view, by, math.min(APPS, lines - 1), inner),
      }),
    })
  end

  local inner = layout.inside(width)
  local half = (inner - style.GAP.group) / 2
  local left = table.move(list, 1, lines, 1, {} :: { Fact })
  local right = table.move(list, lines + 1, #list, 1, {} :: { Fact })

  return style.card({ key = "facts", width = width, height = height }, {
    ui.row({ key = "halves", gap = style.GAP.group, align = "start" }, {
      ui.column({ key = "left", width = half, gap = 0 }, facts.draw(left, half, FACT_HEIGHT)),
      ui.column({ key = "right", width = half, gap = 0 }, facts.draw(right, half, FACT_HEIGHT)),
    }),
  })
end

function M.draw(id: string, view: views.View, width: number): UiNode
  local describe = assert(DETAILS[id], "a card without details")
  local details = describe(view)
  local graph = if id == "cores" then "processor" else id
  local nodes = { plot.history(graph, view, width, plot.chrome() + style.text(GRAPH_HEIGHT)) }

  if details.cards then
    local more = details.cards(width)
    table.move(more, 1, #more, #nodes + 1, nodes)
  end

  table.insert(nodes, columns(view, details, width))

  return ui.column({ key = "details", width = width, gap = layout.GAP }, nodes)
end

return table.freeze(M)
