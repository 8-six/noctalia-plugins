--!strict
-- A narrow column with the numbers that matter and the busiest apps.

local busiest = require("./busiest.luau")
local chart = require("../ui/chart.luau")
local disks = require("./disks.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local keys = require("../lib/keys.luau")
local label = require("../shared/label.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local rate = require("./rate.luau")
local style = require("../ui/style.luau")
local title = require("./title.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local WIDTH = 400 - 2 * tokens.PANEL_PADDING -- of the manifest
local INSIDE = layout.inside(WIDTH)
local PROCESSOR_HEIGHT, NETWORK_HEIGHT = 84, 60
local BLOCK_PITCH, BLOCK_HEIGHT = 9, 10
local APPS, SHARE_CELL = 5, 48

local M = {}

local function resource(key: string, name: string, detail: string, share: number, role: style.Role): UiNode
  local color = meter.color(share, style.color(role))

  return ui.column({ key = key, gap = style.GAP.icon }, {
    ui.row({ key = "words", gap = style.SPACE.sm, align = "center" }, {
      label.value(name, { fontWeight = "medium" }),
      ui.spacer({ flexGrow = 1 }),
      label.quiet(detail),
      label.cell(style.text(SHARE_CELL), "end", label.value(format.percent(share), { fontWeight = "semibold" })),
    }),
    meter.level(INSIDE // BLOCK_PITCH, INSIDE, BLOCK_HEIGHT, { { share = share, color = color } }),
  })
end

local function resources(view: views.View): UiNode
  local current = view.current
  local used, total = current.memory.usedBytes, current.memory.totalBytes
  local list = {
    resource(
      "memory",
      noctalia.tr("memory"),
      `{format.bytes(used)} / {format.bytes(total)}`,
      memory.share(used, total),
      "memory"
    ),
  }

  if current.graphics then
    local degrees = format.degrees(current.graphics.celsius)
    table.insert(list, resource("graphics", noctalia.tr("graphics"), degrees, current.graphics.use or 0, "graphics"))
  end

  if view.hasDisks then
    for index, mount in current.disks.mounts do
      local size = `{format.bytes(mount.usedBytes)} / {format.bytes(mount.totalBytes)}`
      local node = resource(mount.path, mount.path, size, memory.share(mount.usedBytes, mount.totalBytes), "disks")

      if index == 1 then
        node = ui.column({ key = "main", gap = style.GAP.icon }, { node, disks.about(current.disks, INSIDE) })
      end

      table.insert(list, node)
    end
  end

  return style.card({ key = "resources", width = WIDTH, gap = style.SPACE.md }, list)
end

local function apps(view: views.View): UiNode
  return style.card({ key = "apps", width = WIDTH }, {
    title.draw(noctalia.tr("apps"), {}),
    busiest.draw(view, "cpu", APPS, INSIDE),
    ui.button({
      key = "all",
      text = noctalia.tr("all_processes"),
      variant = "outline",
      controlSize = "sm",
      fontSize = style.TYPE.dense,
      onClick = function()
        noctalia.togglePanel(keys.PANEL_PREFIX .. "focus")
      end,
    }),
  })
end

function M.draw(view: views.View): UiNode
  local current = view.current
  local processor = current.processor
  local cards = {
    style.card({ key = "processor", width = WIDTH }, {
      title.draw(noctalia.tr("processor"), {
        label.quiet(format.degrees(processor.celsius)),
        label.value(format.percent(processor.use), {
          fontSize = style.TYPE.title,
          fontWeight = "bold",
          color = meter.color(processor.use, style.color("processor")),
        }),
      }),
      chart.draw({
        width = INSIDE,
        height = PROCESSOR_HEIGHT,
        points = histories.points(view.history.processor, 1),
        color = style.color("processor"),
        hasGrid = true,
      }),
    }),
    resources(view),
  }

  if view.hasNetwork then
    table.insert(
      cards,
      style.card({ key = "network", width = WIDTH }, {
        title.draw(noctalia.tr("network"), {
          rate.draw("received", current.network.received),
          rate.draw("sent", current.network.sent),
        }),
        chart.mirrored(INSIDE, NETWORK_HEIGHT, view.history.received, view.history.sent, 0.6),
      })
    )
  end

  table.insert(cards, apps(view))

  return ui.column({ key = "compact", width = WIDTH, gap = layout.GAP }, cards)
end

return table.freeze(M)
