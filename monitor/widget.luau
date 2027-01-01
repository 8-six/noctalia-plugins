--!strict
-- [[widget]] Processor, memory, GPU and disk at a glance. A click opens the panel of the settings.

local client = require("./lib/client.luau")
local designs = require("./widget/designs.luau")
local format = require("./lib/format.luau")
local keys = require("./lib/keys.luau")
local mirror = require("./shared/mirror.luau")
local options = require("./widget/options.luau")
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

local own: options.Options

local function draw()
  local snapshot = client.snapshot()
  local current = if snapshot then snapshot.sample else nil
  local node = if current then designs.draw(own, current, barWidget.isVertical()) else nil
  barWidget.setVisible(node ~= nil)

  if current and node then
    barWidget.render(node)
    barWidget.setTooltip(tooltip(current))
  end
end

local function follow()
  style.follow()
  own = options.read(noctalia.getConfig, barWidget.isVertical())
end

function onConfigChanged()
  follow()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_PREFIX .. tostring(noctalia.getConfig("layout") or "focus"))
end

follow()
mirror.watch(keys.SNAPSHOT, draw)
draw()
