--!strict
-- The disks in a small card, in the design of the settings or of the card.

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
local views = require("./view.luau")

type Draw = (view: views.View) -> cards.Tile

local RATES_LEAST = 130 -- width with room for what a disk reads and writes
local PATH = 92 -- how wide it can be beside the title
local NAME, SHARE = 52, 34 -- of a line of the volumes
local VOLUMES = 3
local BLOCK_PITCH, BLOCK_HEIGHT = 9, 12
local BAR, THIN_BAR = 4, 3

local M = {}

local function use(mount: sample.Mount): number
  return memory.share(mount.usedBytes, mount.totalBytes)
end

local function color(mount: sample.Mount): UiColor
  return meter.color(use(mount), style.color("disks"))
end

local function alarm(mount: sample.Mount): UiColor?
  return if color(mount) == "error" then "error" else nil
end

local function level(mount: sample.Mount, width: number): UiNode
  return meter.level(width // BLOCK_PITCH, width, BLOCK_HEIGHT, { { share = use(mount), color = color(mount) } })
end

-- Another disk that is almost full goes before what the main one has to say.
local function detail(current: sample.Disks, usual: string?): UiNode
  local path = current.mounts[1].path

  return disks.warning(current, PATH)
    or label.quiet(usual or (if current.celsius then format.degrees(current.celsius) else path), { maxWidth = PATH })
end

local function graph(history: histories.History, width: number, height: number): UiNode
  return chart.mirrored(width, height - 1, history.read, history.written, 0.5)
end

local function used(view: views.View, foot: (width: number, height: number) -> UiNode): cards.Tile
  local current = view.current.disks
  local main = current.mounts[1]

  return {
    detail = detail(current),
    value = format.percent(use(main)),
    beside = disks.free(main),
    color = alarm(main),
    foot = foot,
  }
end

local function volume(mount: sample.Mount, width: number, height: number): UiNode
  local name, share = style.text(NAME), style.text(SHARE)

  return ui.row({ key = mount.path, height = height, gap = style.SPACE.sm, align = "center" }, {
    label.cell(name, "start", label.quiet(mount.path)),
    meter.bar(use(mount), color(mount), width - name - share - 2 * style.SPACE.sm, BAR),
    label.cell(
      share,
      "end",
      label.value(format.percent(use(mount)), { fontSize = style.TYPE.dense, color = alarm(mount) })
    ),
  })
end

local DESIGNS: { [style.DiskCard]: Draw } = {
  graph = function(view)
    return used(view, function(width, height)
      return graph(view.history, width, height)
    end)
  end,
  summary = function(view)
    local current = view.current.disks

    return used(view, function(width, height)
      return ui.column({ key = "disk", height = height, justify = "end", gap = style.SPACE.sm }, {
        if width >= style.text(RATES_LEAST)
          then ui.row({ key = "rates", width = width, justify = "space_between" }, disks.rates(current, width))
          else ui.spacer({ key = "rates" }),
        level(current.mounts[1], width),
      })
    end)
  end,
  volumes = function(view)
    local current = view.current.disks
    local count = math.min(#current.mounts, VOLUMES)

    return {
      -- The ones that do not show can still be full.
      detail = detail(current),
      foot = function(width, height)
        local lines: { UiNode } = {}

        for index = 1, count do
          lines[index] = volume(current.mounts[index], width, height // VOLUMES)
        end

        return ui.column({ key = "volumes", height = height, gap = 0 }, lines)
      end,
    }
  end,
  space = function(view)
    local current = view.current.disks
    local main = current.mounts[1]

    return {
      detail = detail(current),
      value = format.bytes(main.totalBytes - main.usedBytes),
      beside = noctalia.tr("free_of", { total = format.bytes(main.totalBytes) }),
      color = alarm(main),
      foot = function(width, height)
        return ui.column({ key = "space", height = height, justify = "end" }, { level(main, width) })
      end,
    }
  end,
  speed = function(view)
    local current = view.current.disks
    local main = current.mounts[1]

    return {
      detail = detail(current, format.percent(use(main))),
      foot = function(width: number, height: number)
        local line = disks.lineHeight()

        return ui.column({ key = "speed", height = height, gap = style.SPACE.xs }, {
          if width >= style.text(RATES_LEAST) then disks.arrows(current, width) else ui.spacer({ height = line }),
          graph(view.history, width, height - line - THIN_BAR - 2 * style.SPACE.xs),
          meter.bar(use(main), color(main), width, THIN_BAR),
        })
      end,
    }
  end,
}

function M.describe(view: views.View): cards.Tile
  return DESIGNS[style.diskCard()](view)
end

return table.freeze(M)
