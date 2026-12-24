--!strict
-- What surrounds the screens: the header, warnings and the message at the bottom.

local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local motion = require("../ui/motion.luau")
local style = require("../ui/style.luau")

type Panel = context.Panel

export type Home = {
  columns: number,
  hasConnections: boolean,
  hasCards: boolean,
  cycleColumns: () -> (),
  toggleSize: () -> (),
}

local HEADER, BADGE = style.CONTROL.lg, style.CONTROL.md

local M = {}

function M.height(): number
  return style.text(HEADER)
end

local function brand(self: Panel): UiNode
  local status = self.status
  local detail = ""

  if status then
    detail = noctalia.trp("panel.cards", status.cards)

    if status.isOffline then
      detail ..= ` · {noctalia.tr("panel.offline")}`
    elseif status.errors > 0 then
      detail ..= ` · {noctalia.trp("panel.errors", status.errors)}`
    end
  end

  local hasTrouble = status ~= nil and (status.isOffline or status.errors > 0)

  return ui.row({ key = "brand", gap = style.SPACE.md, align = "center" }, {
    ui.row({
      width = BADGE,
      height = BADGE,
      radius = style.radius(style.RADIUS.lg),
      fill = "primary/0.14",
      align = "center",
      justify = "center",
    }, {
      ui.glyph({ name = "chart-area-line", size = style.GLYPH.lg, color = "primary" }),
    }),
    ui.column({ gap = 0 }, {
      ui.label({
        text = noctalia.tr("title"),
        fontSize = style.TYPE.title,
        fontWeight = "bold",
      }),
      ui.label({
        text = detail,
        fontSize = style.TYPE.mini,
        color = if hasTrouble then "error" else "on_surface_variant",
      }),
    }),
  })
end

local function heading(title: string, onBack: () -> ()): UiNode
  return ui.row({ key = "heading", gap = style.SPACE.sm, align = "center" }, {
    kit.iconButton("back", "arrow-left", noctalia.tr("common.back"), onBack),
    ui.label({ text = title, fontSize = style.TYPE.title, fontWeight = "bold", maxLines = 1 }),
  })
end

-- Only what can be used now: with nothing connected, the screen has its own button for that.
local function homeButtons(self: Panel, home: Home): { UiNode }
  local buttons: { UiNode } = {}

  if home.hasCards then
    local tip = noctalia.tr("panel.columns", { count = home.columns })
    table.insert(buttons, kit.iconButton("columns", "layout-columns", tip, home.cycleColumns))

    table.insert(
      buttons,
      kit.iconButton("refresh-all", "refresh", noctalia.tr("panel.refresh_all"), function()
        context.send(self, "card.refresh", { id = "all" })
      end)
    )
  end

  table.insert(
    buttons,
    kit.iconButton("settings", "settings", noctalia.tr("panel.settings"), function()
      noctalia.openSettings()
    end)
  )

  if home.hasConnections then
    table.insert(
      buttons,
      kit.iconButton("connections", "plug-connected", noctalia.tr("conn.title"), function()
        context.go(self, "connections")
      end)
    )
  end

  if home.hasCards then
    table.insert(
      buttons,
      kit.button("add", noctalia.tr("add.short"), "plus", "primary", function()
        context.go(self, "add")
      end)
    )
  end

  return buttons
end

-- `title` is nil on the home screen.
function M.header(self: Panel, title: string?, onBack: () -> (), home: Home): UiNode
  local children = { if title then heading(title, onBack) else brand(self), ui.spacer({ key = "gap", flexGrow = 1 }) }

  if title == nil then
    for _, button in homeButtons(self, home) do
      table.insert(children, button)
    end
  end

  local glyph = if self.isExpanded then "arrows-minimize" else "arrows-maximize"
  local tip = noctalia.tr(if self.isExpanded then "panel.shrink" else "panel.expand")
  table.insert(children, kit.iconButton("size", glyph, tip, home.toggleSize))

  table.insert(
    children,
    kit.iconButton("close", "x", noctalia.tr("common.close"), function()
      panel.close()
    end)
  )

  return ui.row({ key = "header", height = M.height(), gap = style.SPACE.sm, align = "center" }, children)
end

function M.warning(self: Panel): UiNode?
  local config = self.config

  if config == nil or not (config.isReadOnly or config.warning) then
    return nil
  end

  local message = if config.isReadOnly then noctalia.tr("panel.read_only") else config.warning or ""

  return kit.banner("warning", message, "alert-triangle", "error", self.width)
end

function M.snack(self: Panel): UiNode?
  local snack = self.snack

  if snack == nil then
    return nil
  end

  local shown = motion.value(self.animator, "snack", if snack.isLeaving then 0 else 1, motion.FAST_SPATIAL)

  if snack.isLeaving and shown <= 0.02 then
    self.snack = nil
    return nil
  end

  local color = if snack.isError then "on_error_container" else "on_surface"
  local children = {
    ui.glyph({
      name = if snack.isError then "alert-triangle" else "circle-check",
      color = if snack.isError then color else "primary",
    }),
    ui.label({ text = snack.message, fontSize = style.TYPE.body, color = color, flexGrow = 1, maxLines = 3 }),
  }
  local action = snack.action

  if action then
    table.insert(
      children,
      kit.button("undo", snack.actionLabel or "", "arrow-back-up", "ghost", function()
        snack.isLeaving = true
        action()
      end)
    )
  end

  return ui.row({
    key = "snack",
    minHeight = kit.BANNER_HEIGHT,
    gap = style.SPACE.sm,
    align = "center",
    paddingH = style.SPACE.lg,
    paddingV = style.SPACE.sm,
    radius = style.radius(style.RADIUS.lg),
    fill = if snack.isError then "error_container" else "surface_container_highest",
    opacity = math.clamp(shown, 0, 1),
    translateY = (1 - shown) * style.SPACE.lg,
  }, children)
end

return table.freeze(M)
