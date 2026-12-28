--!strict
-- The Flatpak apps with an update: one line for all of them, and the list that opens below it.

local flatpak = require("../lib/flatpak.luau")
local label = require("../ui/label.luau")
local line = require("./line.luau")
local motion = require("./motion.luau")
local spinner = require("./spinner.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../lib/tokens.luau")

export type Handlers = { updateApp: (string) -> (), toggleList: () -> () }

local SPACE, GAP = style.SPACE, style.GAP
local SIZE_WIDTH = 60 -- of "148.0 MB"
local ROW = style.CONTROL.sm
local ICON = line.ICON -- so the names line up with the titles

local M = {}

local function icon(path: string?): UiNode
  if path then
    return ui.image({ key = "icon", path = path, width = ICON, height = ICON, fit = "contain" })
  end

  return ui.glyph({ key = "icon", name = "package", size = ICON, color = "on_surface_variant" })
end

local function row(
  app: flatpak.Application,
  apps: flatpak.Apps,
  state: motion.Motion,
  width: number,
  onUpdate: (string) -> ()
): UiNode
  local size = style.text(SIZE_WIDTH)
  local trailing = if apps.updating == app.ref
    then spinner.draw(state)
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

  return ui.row({ key = app.ref, width = width, height = ROW, gap = GAP.block, align = "center" }, {
    icon(if app.icon ~= "" then app.icon else nil),
    label.value(app.name, { key = "name", flexGrow = 1, maxWidth = width - ICON - size - ROW - 3 * GAP.block }),
    label.quiet(app.size, { key = "size" }),
    trailing,
  })
end

function M.list(
  apps: flatpak.Apps,
  state: motion.Motion,
  width: number,
  maxRows: number,
  onUpdate: (string) -> ()
): UiNode
  local isScrolling = #apps.list > maxRows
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
  local height = (ROW + SPACE.xs) * maxRows + ROW / 2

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

-- What is at the end of the line. `hasButton` when no other button in the card updates all apps.
local function ending(
  apps: flatpak.Apps,
  state: motion.Motion,
  isOpen: boolean,
  hasButton: boolean,
  handlers: Handlers
): { UiNode }
  if #apps.list == 0 then
    return if apps.updating
      then { spinner.draw(state) }
      elseif apps.hasChecked and not apps.hasCheckFailed then { line.done() }
      else {}
  end

  local toggle = ui.button({
    key = "toggle",
    glyph = if isOpen then "chevron-up" else "chevron-down",
    variant = "ghost",
    controlSize = "sm",
    tooltip = noctalia.tr(if isOpen then "apps.hide" else "apps.show"),
    onClick = handlers.toggleList,
  })

  if apps.updating == flatpak.ALL then
    return { spinner.draw(state), toggle }
  elseif not hasButton then
    return { toggle }
  end

  return {
    ui.button({
      key = "all",
      glyph = "download",
      variant = "ghost",
      controlSize = "sm",
      tooltip = noctalia.tr("apps.update_all_apps"),
      enabled = apps.updating == nil,
      onClick = function()
        handlers.updateApp(flatpak.ALL)
      end,
    }),
    toggle,
  }
end

function M.line(
  apps: flatpak.Apps,
  state: motion.Motion,
  width: number,
  isOpen: boolean,
  hasButton: boolean,
  handlers: Handlers
): UiNode
  local count = #apps.list
  local buttons = ending(apps, state, isOpen, hasButton, handlers)
  motion.showRows(state, count)

  local hasFailed = apps.updating == nil and flatpak.hasFailed(apps)
  local color = if hasFailed then "error" elseif count > 0 then style.color("primary") else nil

  return line.draw({
    key = "apps",
    glyph = "apps",
    color = color,
    title = if count > 0 then noctalia.trp("apps.count", count) else noctalia.tr("apps.title"),
    detail = text.apps(apps),
    isError = hasFailed,
    trailing = if #buttons > 0 then ui.row({ key = "buttons" }, buttons) else nil,
    trailingWidth = #buttons * style.CONTROL.sm,
    onClick = if count > 0 then handlers.toggleList else nil,
  }, width)
end

return table.freeze(M)
