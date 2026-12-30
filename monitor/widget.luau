--!strict
-- [[widget]] Processor, memory and GPU at a glance. A click opens the panel of the settings.

local client = require("./lib/client.luau")
local designs = require("./widget/designs.luau")
local format = require("./lib/format.luau")
local keys = require("./lib/keys.luau")
local mirror = require("./shared/mirror.luau")
local sample = require("./lib/sample.luau")
local style = require("./ui/style.luau")

local function tooltip(current: sample.Sample): { TooltipRow }
  local processor, memory, network = current.processor, current.memory, current.network
  local used = { used = format.bytes(memory.usedBytes), total = format.bytes(memory.totalBytes) }

  return {
    {
      key = noctalia.tr("processor"),
      value = `{format.percent(processor.use)} · {format.degrees(processor.celsius)}`,
    },
    { key = noctalia.tr("memory"), value = noctalia.tr("used_of", used) },
    { key = noctalia.tr("network"), value = `{format.rate(network.received)} · {format.rate(network.sent)}` },
  }
end

local function draw()
  local snapshot = client.snapshot()
  local current = if snapshot then snapshot.sample else nil
  barWidget.setVisible(current ~= nil)

  if current == nil then
    return
  end

  local design = noctalia.getConfig("design") :: designs.Design -- a select of the manifest
  barWidget.render(if barWidget.isVertical() then designs.drawVertical(current) else designs.draw(design, current))
  barWidget.setTooltip(tooltip(current))
end

function onConfigChanged()
  style.follow()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_PREFIX .. tostring(noctalia.getConfig("layout") or "focus"))
end

style.follow()
mirror.watch(keys.SNAPSHOT, draw)
draw()
