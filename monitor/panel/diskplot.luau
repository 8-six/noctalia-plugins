--!strict
-- The disks in a large card, in the design of the settings or of the card. Each one fills the height it gets, and leaves out what
-- does not fit.

local cards = require("./cards.luau")
local chart = require("../ui/chart.luau")
local disks = require("./disks.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local label = require("../shared/label.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

type Draw = (view: views.View, room: number) -> cards.Plot

local CHART_LEAST = 28
local MODEL, PATH = 180, 110 -- how wide they can be beside the title
local BIG, STATS = 26, 36 -- heights
local STAT_LEAST = 88 -- width of one
local BLOCK_PITCH, BLOCK_HEIGHT, BAR = 9, 14, 6
local HALVES_LEAST = 340 -- width with room for the graph beside the volumes

local M = {}

local function pitch(): number
  return disks.lineHeight() + style.SPACE.sm
end

local function column(children: { UiNode }): UiNode
  return ui.column({ key = "body", gap = style.SPACE.sm }, children)
end

local function graph(history: histories.History, width: number, height: number): UiNode
  return chart.mirrored(width, height - 1, history.read, history.written, 0.5)
end

-- As many of the disks as fit, from `first` on.
local function lines(current: sample.Disks, first: number, width: number, height: number): { UiNode }
  local nodes: { UiNode } = {}

  for index = first, math.min(#current.mounts, first - 1 + height // pitch()) do
    table.insert(nodes, disks.line(current.mounts[index], width))
  end

  return nodes
end

local function identity(current: sample.Disks): { UiNode }
  local numbers = { label.quiet(current.model or current.mounts[1].path, { maxWidth = MODEL }) }

  if current.celsius then
    table.insert(numbers, label.quiet(format.degrees(current.celsius)))
  end

  return numbers
end

-- A disk with its bar under the words.
local function volume(mount: sample.Mount, width: number, isShort: boolean): UiNode
  local use = memory.share(mount.usedBytes, mount.totalBytes)
  local amount = if isShort
    then disks.free(mount)
    else noctalia.tr("used_of", { used = format.bytes(mount.usedBytes), total = format.bytes(mount.totalBytes) })

  return ui.column({ key = mount.path, gap = style.SPACE.xs }, {
    ui.row({ key = "words", width = width, height = disks.lineHeight(), align = "center", gap = style.SPACE.sm }, {
      label.value(mount.path, { fontSize = style.TYPE.dense, fontWeight = "medium", maxWidth = width / 2 }),
      ui.spacer({ flexGrow = 1 }),
      label.quiet(amount),
    }),
    meter.bar(use, meter.color(use, style.color("disks")), width, BAR),
  })
end

local function volumes(current: sample.Disks, width: number, height: number, isShort: boolean): UiNode
  local size = disks.lineHeight() + style.SPACE.xs + BAR + style.SPACE.sm

  -- The gap is only between them.
  if (height + style.SPACE.sm) // size < #current.mounts then
    return column(lines(current, 1, width, height + style.SPACE.sm))
  end

  local nodes: { UiNode } = {}

  for index, mount in current.mounts do
    nodes[index] = volume(mount, width, isShort)
  end

  return column(nodes)
end

local function stat(name: string, value: string, width: number): UiNode
  return ui.column({ key = name, width = width, gap = 0 }, {
    label.quiet(noctalia.tr(name)),
    label.value(value, { fontWeight = "semibold" }),
  })
end

-- The first ones, if there is no room for all.
local function stats(current: sample.Disks, width: number): UiNode
  local list = {
    { "facts.reading", format.rate(current.read) },
    { "facts.writing", format.rate(current.written) },
    { "facts.active", format.percent(current.activity) },
  }

  if current.celsius then
    table.insert(list, { "facts.temperature", format.degrees(current.celsius) })
  end

  local count = math.clamp(width // style.text(STAT_LEAST), 1, #list)
  local nodes: { UiNode } = {}

  for index = 1, count do
    nodes[index] = stat(list[index][1], list[index][2], width / count)
  end

  return ui.row({ key = "stats", height = style.text(STATS), gap = 0, align = "end" }, nodes)
end

local function headline(main: sample.Mount): UiNode
  local free, total = format.bytes(main.totalBytes - main.usedBytes), format.bytes(main.totalBytes)

  return ui.row({ key = "headline", height = style.text(BIG), align = "center", gap = style.SPACE.sm }, {
    label.value(free, { fontSize = tokens.TYPE.header, fontWeight = "bold" }),
    label.quiet(noctalia.tr("free_of", { total = total })),
    ui.spacer({ flexGrow = 1 }),
    label.quiet(main.path, { maxWidth = PATH }),
  })
end

local function space(current: sample.Disks, width: number, height: number): UiNode
  local main = current.mounts[1]
  local use = memory.share(main.usedBytes, main.totalBytes)
  local part = { share = use, color = meter.color(use, style.color("disks")) }
  local children = { headline(main), meter.level(width // BLOCK_PITCH, width, BLOCK_HEIGHT, { part }) }
  local left = height - style.text(BIG) - BLOCK_HEIGHT - style.SPACE.sm

  if left >= style.text(STATS) + style.SPACE.sm then
    left -= style.text(STATS) + style.SPACE.sm
    table.insert(children, stats(current, width))
  end

  local others = lines(current, 2, width, left)
  table.move(others, 1, #others, #children + 1, children)

  return column(children)
end

local function speed(view: views.View, width: number, height: number): UiNode
  local current = view.current.disks

  local function half(size: number, room: number): UiNode
    return column({ graph(view.history, size, room - pitch()), disks.arrows(current, size) })
  end

  if width < HALVES_LEAST then
    return column({ half(width, height - pitch()), disks.line(current.mounts[1], width) })
  end

  local size = (width - style.GAP.group) / 2

  return ui.row({ key = "body", gap = style.GAP.group, align = "start" }, {
    half(size, height),
    volumes(current, size, height, true),
  })
end

-- The numbers end with a disk that is almost full.
local function withWarning(current: sample.Disks, numbers: { UiNode }): { UiNode }
  local warning = disks.warning(current, PATH)

  if warning then
    table.insert(numbers, warning)
  end

  return numbers
end

-- What the details show whatever the design of the card is.
function M.graph(view: views.View, room: number): cards.Plot
  local current = view.current.disks

  return {
    numbers = withWarning(current, disks.rates(current, room)),
    body = function(width, height)
      local under = { disks.about(current, width), disks.line(current.mounts[1], width) }

      while #under > 0 and height - #under * pitch() < CHART_LEAST do
        table.remove(under, 1)
      end

      return column({ graph(view.history, width, height - #under * pitch()), table.unpack(under) })
    end,
  }
end

local DESIGNS: { [style.DiskCard]: Draw } = {
  graph = M.graph,
  summary = function(view, room)
    local current = view.current.disks

    return {
      numbers = disks.rates(current, room),
      body = function(width, height)
        local left = height + style.SPACE.sm -- the last line has no gap after it
        local children: { UiNode } = {}

        if left >= 2 * pitch() then
          table.insert(children, disks.about(current, width))
          left -= pitch()
        end

        local list = lines(current, 1, width, left)
        table.move(list, 1, #list, #children + 1, children)
        left -= #list * pitch() + style.SPACE.sm

        if left >= 2 * CHART_LEAST then
          table.insert(children, 1, graph(view.history, width, left))
        end

        return column(children)
      end,
    }
  end,
  volumes = function(view)
    local current = view.current.disks

    return {
      numbers = identity(current),
      body = function(width, height)
        return volumes(current, width, height, false)
      end,
    }
  end,
  space = function(view)
    local current = view.current.disks

    return {
      numbers = withWarning(current, identity(current)),
      body = function(width, height)
        return space(current, width, height)
      end,
    }
  end,
  speed = function(view)
    local current = view.current.disks

    return {
      numbers = identity(current),
      body = function(width, height)
        return speed(view, width, height)
      end,
    }
  end,
}

function M.describe(view: views.View, room: number): cards.Plot
  return DESIGNS[style.diskCard()](view, room)
end

return table.freeze(M)
