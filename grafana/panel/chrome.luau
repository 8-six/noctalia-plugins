--!strict
-- What surrounds the screens: the header, warnings and the message at the bottom.

local arrange = require("./arrange.luau")
local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local motion = require("../ui/motion.luau")
local style = require("../ui/style.luau")

type Panel = context.Panel

local HEADER = style.CONTROL.sm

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

  return ui.row({ key = "brand", gap = style.SPACE.sm, align = "center", paddingH = style.SPACE.xs }, {
    ui.label({ text = noctalia.tr("title"), fontSize = style.TYPE.caption, fontWeight = "semibold" }),
    ui.label({
      text = detail,
      fontSize = style.TYPE.dense,
      color = if hasTrouble then "error" else "on_surface_variant",
    }),
  })
end

local function heading(title: string, onBack: () -> ()): UiNode
  return ui.row({ key = "heading", gap = style.SPACE.sm, align = "center" }, {
    kit.iconButton("back", "arrow-left", noctalia.tr("common.back"), onBack),
    ui.label({ text = title, fontSize = style.TYPE.title, fontWeight = "bold", maxLines = 1 }),
  })
end

-- Only what can be used now: without cards, the screen has its own button to begin.
local function homeButtons(self: Panel, hasCards: boolean): { UiNode }
  local buttons: { UiNode } = {}

  if hasCards then
    table.insert(
      buttons,
      kit.iconButton("add", "plus", noctalia.tr("add.title"), function()
        context.go(self, "add")
      end)
    )

    table.insert(
      buttons,
      kit.iconButton("refresh-all", "refresh", noctalia.tr("panel.refresh_all"), function()
        context.send(self, "card.refresh", { id = "all" })
      end)
    )
  end

  if hasCards then
    table.insert(
      buttons,
      kit.iconButton("arrange", "layout-dashboard", noctalia.tr("arrange.title"), function()
        arrange.toggle(self)
      end)
    )
  end

  table.insert(
    buttons,
    kit.iconButton("options", "settings", noctalia.tr("options.title"), function()
      context.go(self, "options")
    end)
  )

  return buttons
end

local function arrangeHeader(self: Panel): { UiNode }
  local holding = self.holding
  local isBlocked = holding ~= nil and holding.isBlocked
  local isFull = isBlocked and holding ~= nil and holding.isTallest
  local hint = if isFull then "arrange.full" elseif isBlocked then "arrange.grow" else "arrange.hint"

  return {
    ui.row({ key = "brand", gap = style.SPACE.sm, align = "center", paddingH = style.SPACE.xs }, {
      ui.label({ text = noctalia.tr("arrange.title"), fontSize = style.TYPE.caption, fontWeight = "semibold" }),
      ui.label({
        text = noctalia.tr(hint),
        fontSize = style.TYPE.dense,
        color = if isFull then "error" else "on_surface_variant",
      }),
    }),
    ui.spacer({ key = "gap", flexGrow = 1 }),
    ui.row({ key = "buttons", align = "center" }, {
      kit.iconButton("add", "plus", noctalia.tr("add.title"), function()
        context.go(self, "add")
      end),
      kit.iconButton("reset", "restore", noctalia.tr("arrange.reset"), function()
        arrange.reset(self)
      end),
      kit.iconButton("done", "check", noctalia.tr("arrange.done"), function()
        arrange.toggle(self)
      end),
    }),
  }
end

-- `title` is nil on the home screen.
function M.header(self: Panel, title: string?, onBack: () -> (), hasCards: boolean): UiNode
  if title == nil and self.isArranging then
    return ui.row({ key = "header", height = M.height(), align = "center" }, arrangeHeader(self))
  end

  local children = if title
    then { heading(title, onBack) }
    else {
      brand(self),
      ui.spacer({ key = "gap", flexGrow = 1 }),
      ui.row({ key = "buttons", align = "center" }, homeButtons(self, hasCards)),
    }

  return ui.row({ key = "header", height = M.height(), align = "center" }, children)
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
