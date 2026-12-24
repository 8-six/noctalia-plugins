--!strict
-- The top of the panel: the headphones with their two buttons, or the name of a page.

local headset = require("../lib/headset.luau")
local line = require("./line.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local SPACE, TYPE = style.SPACE, style.TYPE

local M = {}

local function iconButton(key: string, glyph: string, tooltip: string, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    variant = "ghost",
    controlSize = "sm",
    tooltip = tooltip,
    onClick = onClick,
  })
end

function M.plain(glyph: string, title: string, detail: string?, width: number, buttons: { UiNode }?): UiNode
  local count = if buttons then #buttons else 0
  local room = width - line.BADGE - count * style.CONTROL.sm - 2 * SPACE.md

  return ui.row({ key = "header", gap = SPACE.md, align = "center" }, {
    line.badge(glyph, true),
    ui.column({ key = "words", flexGrow = 1, align = "start" }, {
      ui.label({
        key = "title",
        text = title,
        fontSize = TYPE.title,
        fontWeight = "bold",
        maxWidth = room,
        maxLines = 1,
      }),
      ui.label({
        key = "detail",
        text = detail or "",
        visible = detail ~= nil,
        fontSize = TYPE.caption,
        color = "on_surface_variant",
        maxWidth = room,
        maxLines = 2,
      }),
    }),
    ui.row({ key = "buttons", align = "center" }, buttons or {}),
  })
end

function M.headphones(current: headset.Headset, width: number, onRelease: () -> (), onMore: () -> ()): UiNode
  local brand, model = headset.brandAndModel(current.name)
  local buttons: { UiNode } = {}

  if current.status == "ready" then
    buttons = {
      iconButton("release", "device-mobile", noctalia.tr("action.release"), onRelease),
      iconButton("more", "settings", noctalia.tr("page.more"), onMore),
    }
  end

  -- That it is connected goes without saying: its controls are below.
  local detail = if current.status == "ready" then brand else `{brand} · {text.status(current)}`

  return M.plain(text.glyph(current), model, detail, width, buttons)
end

function M.page(title: string, onBack: () -> (), action: UiNode?): UiNode
  local children = {
    iconButton("back", "arrow-left", noctalia.tr("action.back"), onBack),
    ui.label({ key = "title", text = title, fontSize = TYPE.title, fontWeight = "bold", flexGrow = 1, maxLines = 1 }),
  }

  if action then
    table.insert(children, action)
  end

  return ui.row({ key = "header", gap = SPACE.sm, align = "center", minHeight = line.BADGE }, children)
end

return table.freeze(M)
