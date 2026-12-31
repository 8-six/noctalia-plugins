--!strict
-- The blocks below the noise control: two that open a page, and the settings that are on or off.

local equalizer = require("../lib/equalizer.luau")
local headset = require("../lib/headset.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local mark = require("./mark.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

type Switch = { key: string, glyph: string }

local GAP = style.GAP.block
local HEIGHT, PADDING, MARK = 100, 12, 32
local ARROW = 16
local CURVE_WIDTH, BAR, BAR_LEAST = 74, 4, 3
local SWITCH_HEIGHT, SWITCH_GLYPH = 62, 18
local ON, ON_LIT = 0.16, 0.24

local SWITCHES: { Switch } = {
  { key = "game", glyph = "device-gamepad-2" },
  { key = "ldac", glyph = "wave-sine" },
  { key = "two_devices", glyph = "devices" },
}

local M = {}

-- Small bars around the middle, one per band.
local function curve(gains: { number }, limit: number): UiNode
  local bars: { UiNode } = {}
  local half = MARK / 2

  for i, gain in gains do
    local height = math.max(BAR_LEAST, math.round(math.min(math.abs(gain), limit) / limit * half))
    bars[i] = ui.box({
      key = `bar{i}`,
      width = BAR,
      height = height,
      radius = style.softened(BAR / 2),
      fill = if gain == 0 then "primary/0.45" else "primary",
      translateY = if gain > 0 then half - height else half,
    })
  end

  return ui.row({
    key = "curve",
    width = CURVE_WIDTH,
    height = MARK,
    align = "start",
    justify = "space_between",
  }, bars)
end

local function opener(
  key: string,
  picture: UiNode,
  title: string,
  detail: string,
  width: number,
  onClick: () -> ()
): UiNode
  local room = width - 2 * PADDING

  local node = ui.column({
    key = key,
    width = width,
    height = style.text(HEIGHT),
    padding = PADDING,
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
    border = style.border(),
    justify = "space_between",
    align = "start",
    onClick = onClick,
  }, {
    ui.row({ key = "top", width = room, align = "start", justify = "space_between" }, {
      picture,
      ui.glyph({ key = "arrow", name = "chevron-right", size = ARROW, color = "on_surface_variant" }),
    }),
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, {
      label.value(title, { key = "title", fontWeight = "semibold", maxWidth = room }),
      label.quiet(detail, { key = "detail", maxWidth = room }),
    }),
  })

  return lit.on(key, node, style.cardLit())
end

local function buttonsInUse(current: headset.Headset): number
  local count = 0

  for _, slot in current.features.keys do
    local assigned = current.state.keys[slot]

    if assigned and assigned ~= "none" then
      count += 1
    end
  end

  return count
end

local function openers(view: views.View): { UiNode }
  local current = view.current
  local width = (view.width - GAP) / 2
  local tiles: { UiNode } = {}
  local chosen = current.state.equalizer

  if chosen then
    local gains = equalizer.gainsOf(chosen, current.features)
    local picture = if gains
      then curve(gains, current.features.equalizer.limit)
      else mark.draw("adjustments", "on_surface", MARK)

    table.insert(
      tiles,
      opener("equalizer", picture, noctalia.tr("page.equalizer"), text.preset(chosen), width, function()
        view.show("equalizer")
      end)
    )
  end

  if next(current.state.keys) then
    local isEarbuds = text.isEarbuds(current)
    local used = noctalia.tr("buttons.used", { count = buttonsInUse(current), total = #current.features.keys })

    table.insert(
      tiles,
      opener(
        "buttons",
        mark.draw(if isEarbuds then "hand-finger" else "hand-click", "on_surface", MARK),
        noctalia.tr(if isEarbuds then "page.touches" else "page.buttons"),
        if current.state.touch == false then noctalia.tr("buttons.off") else used,
        width,
        function()
          view.show("buttons")
        end
      )
    )
  end

  return tiles
end

local function switch(view: views.View, found: Switch, isOn: boolean, width: number): UiNode
  local key = found.key
  local hint = `{noctalia.tr(`setting.{key}`)}: {noctalia.tr(`detail.{key}`)}`

  local node = ui.column({
    key = key,
    width = width,
    height = style.text(SWITCH_HEIGHT),
    gap = style.GAP.icon,
    radius = style.radius(style.RADIUS.xl),
    fill = if isOn then `primary/{ON}` else style.cardFill(),
    border = if isOn then "primary" else style.border(),
    align = "center",
    justify = "center",
    tooltip = hint,
    onClick = function()
      view.change(key, not isOn)
    end,
  }, {
    ui.glyph({ key = "glyph", name = found.glyph, size = SWITCH_GLYPH, color = if isOn then "primary" else nil }),
    label.quiet(noctalia.tr(`short.{key}`), {
      key = "name",
      color = if isOn then "on_surface" else nil,
      fontWeight = if isOn then "medium" else nil,
      maxWidth = width - style.GAP.icon,
    }),
  })

  return lit.on(`switch:{key}`, node, if isOn then { fill = `primary/{ON_LIT}` } else style.cardLit())
end

local function switches(view: views.View): { UiNode }
  local has: { Switch } = {}

  for _, found in SWITCHES do
    if views.value(view, found.key) ~= nil then
      table.insert(has, found)
    end
  end

  local width = (view.width - (#has - 1) * GAP) / math.max(1, #has)
  local nodes: { UiNode } = {}

  for i, found in has do
    nodes[i] = switch(view, found, views.value(view, found.key) == true, width)
  end

  return nodes
end

function M.draw(view: views.View): { UiNode }
  local rows = {
    { key = "pages", tiles = openers(view) },
    { key = "switches", tiles = switches(view) },
  }
  local nodes: { UiNode } = {}

  for _, row in rows do
    if #row.tiles > 0 then
      table.insert(nodes, ui.row({ key = row.key, gap = GAP }, row.tiles))
    end
  end

  return nodes
end

return table.freeze(M)
