--!strict
-- [[widget]] An icon that says whether the keys work, with the details under the pointer.

local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")
local mirror = require("./shared/mirror.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")

local ICON = 15 -- as in the other widgets

local function chosen(key: string, default: string): string
  local value = noctalia.getConfig(key)

  return if type(value) == "string" and value ~= "" then value else default
end

local function colorOf(state: client.State?, trouble: string?): string
  local isIdle = state == nil or not state.book.choices.isOn or #state.book.accounts + #state.book.servers == 0

  if trouble and not isIdle then
    return chosen("color_problem", "error")
  end

  return if isIdle then style.tint("on_surface_variant", 0.5) else chosen("color", "on_surface")
end

local function tooltip(state: client.State?, trouble: string?): { TooltipRow }
  local isOn = state ~= nil and state.book.choices.isOn
  local rows: { TooltipRow } = {
    { key = noctalia.tr("title"), value = trouble or (if isOn then "1Password" else noctalia.tr("off")) },
  }

  if state then
    table.insert(rows, { key = noctalia.tr("accounts.title"), value = tostring(#state.book.accounts) })
    local last = state.uses[1]

    if last then
      table.insert(rows, { key = last.name, value = `{text.what(last)} · {text.age(last.at)}` })
    end
  end

  return rows
end

local function draw()
  local state = client.state()
  local trouble = if state then text.trouble(state) else nil

  barWidget.render(ui.glyph({
    key = "status",
    name = chosen("glyph", "key"),
    size = ICON,
    color = colorOf(state, trouble),
  }))
  barWidget.setTooltip(tooltip(state, trouble))
  barWidget.setVisible(noctalia.getConfig("always_show") ~= false or trouble ~= nil)
end

function onConfigChanged()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_ID)
end

mirror.watch(keys.STATE, draw)
draw()
