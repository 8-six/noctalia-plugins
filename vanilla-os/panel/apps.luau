--!strict
-- The Flatpak apps with an update, each with a button of its own, and one button for all.

local flatpak = require("../lib/flatpak.luau")
local motion = require("./motion.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../lib/tokens.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local ROW = style.CONTROL.sm
local ICON_ROOM = style.CONTROL.sm -- as wide as the letters of the versions, so the names line up
local ICON = TYPE.header + SPACE.xs
local MAX_ROWS = 3
local DEGREES = 360

local M = {}

local function icon(path: string?): UiNode
  local picture = if path
    then ui.image({ key = "image", path = path, width = ICON, height = ICON, fit = "contain" })
    else ui.glyph({ key = "glyph", name = "package", size = ICON, color = "on_surface_variant" })

  return ui.row({ key = "icon", width = ICON_ROOM }, { picture })
end

local function spinner(state: motion.Motion): UiNode
  return ui.column({ key = "spinner", width = ROW, height = ROW, align = "center", justify = "center" }, {
    ui.glyph({ name = "loader-2", color = "primary", rotation = motion.turn(state) * DEGREES }),
  })
end

local function row(
  app: flatpak.Application,
  apps: flatpak.Apps,
  state: motion.Motion,
  width: number,
  onUpdate: (string) -> ()
): UiNode
  local size = style.text(TYPE.mini * 5)
  local trailing = if apps.updating == app.ref
    then spinner(state)
    else ui.button({
      key = "update",
      glyph = "download",
      variant = "ghost",
      controlSize = "sm",
      tooltip = noctalia.tr("apps.update_one", { name = app.name }),
      enabled = apps.updating == nil,
      onClick = function()
        -- Right after a row has gone, another app is under the pointer.
        if motion.takesRowClicks(state) then
          onUpdate(app.ref)
        end
      end,
    })

  return ui.row({ key = app.ref, width = width, height = ROW, gap = SPACE.md, align = "center" }, {
    icon(if app.icon ~= "" then app.icon else nil),
    ui.label({
      key = "name",
      text = app.name,
      flexGrow = 1,
      maxWidth = width - ICON_ROOM - size - ROW - 3 * SPACE.md,
      maxLines = 1,
    }),
    ui.label({ key = "size", text = app.size, fontSize = TYPE.mini, color = "on_surface_variant", maxLines = 1 }),
    trailing,
  })
end

local function rows(apps: flatpak.Apps, state: motion.Motion, width: number, onUpdate: (string) -> ()): UiNode
  local isScrolling = #apps.list > MAX_ROWS
  local room = if isScrolling then width - tokens.SCROLL_GUTTER else width
  local children: { UiNode } = {}

  for i, app in apps.list do
    children[i] = row(app, apps, state, room, onUpdate)
  end

  if not isScrolling then
    return ui.column({ key = "rows", gap = SPACE.xs, align = "start" }, children)
  end

  -- Half a row more shows that there is something below. The scroll keeps a margin of its own, so it
  -- starts further left and higher to line up with the title and with a list that does not scroll.
  local inset, insetTop = tokens.SCROLL_INSET, tokens.SCROLL_INSET_TOP
  local height = (ROW + SPACE.xs) * MAX_ROWS + ROW / 2

  return ui.column({
    key = "view",
    width = width + 2 * inset,
    height = height,
    align = "stretch",
    translateX = -inset,
  }, {
    ui.column({ key = "frame", height = height + insetTop, align = "stretch", translateY = -insetTop }, {
      ui.scroll({ key = "scroll", flexGrow = 1, gap = SPACE.xs }, children),
    }),
  })
end

function M.draw(apps: flatpak.Apps?, state: motion.Motion, width: number, onUpdate: (string) -> ()): UiNode?
  if apps == nil then
    return nil
  end

  local room = width - 2 * SPACE.lg
  local isFailed = flatpak.hasFailed(apps)
  motion.showRows(state, #apps.list)
  local words = ui.column({ key = "words", flexGrow = 1, align = "start" }, {
    ui.label({ key = "title", text = noctalia.tr("apps.title"), fontWeight = "medium", maxLines = 1 }),
    ui.label({
      key = "detail",
      text = text.apps(apps),
      fontSize = TYPE.mini,
      color = if isFailed then "error" else "on_surface_variant",
      maxLines = 1,
    }),
  })
  local head = { words }

  if apps.updating == flatpak.ALL then
    table.insert(head, spinner(state))
  elseif #apps.list > 0 then
    table.insert(
      head,
      ui.button({
        key = "all",
        text = noctalia.tr("apps.update_all"),
        variant = "outline",
        controlSize = "sm",
        enabled = apps.updating == nil,
        onClick = function()
          onUpdate(flatpak.ALL)
        end,
      })
    )
  end

  local children = { ui.row({ key = "head", minHeight = ROW, gap = SPACE.md, align = "center" }, head) }

  if #apps.list > 0 then
    table.insert(children, rows(apps, state, room, onUpdate))
  end

  return style.card("apps", children)
end

return table.freeze(M)
