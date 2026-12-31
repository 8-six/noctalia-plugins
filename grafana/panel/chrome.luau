--!strict
-- What surrounds the screens: the header with its messages, and warnings.
-- The compact panel has no header and shows its messages below.

local alerts = require("./alerts.luau")
local arrange = require("./arrange.luau")
local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local motion = require("../shared/motion.luau")
local style = require("../ui/style.luau")
local toolbar = require("../shared/toolbar.luau")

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
  local bell = alerts.bell(self)

  if bell then
    table.insert(buttons, bell)
  end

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

    table.insert(buttons, toolbar.arrangeButton(self.board))
  end

  table.insert(
    buttons,
    kit.iconButton("options", "settings", noctalia.tr("options.title"), function()
      context.go(self, "options")
    end)
  )

  return buttons
end

-- The message fades with its spring, and is gone at the end of it.
local function fade(self: Panel): number?
  local snack = self.snack

  if snack == nil then
    return nil
  end

  local shown = motion.value(self.animator, "snack", if snack.isLeaving then 0 else 1, motion.FAST_SPATIAL)

  if snack.isLeaving and shown <= 0.02 then
    self.snack = nil
    return nil
  end

  return shown
end

local function run(snack: context.Snack)
  local action = snack.action
  snack.isLeaving = true

  if action then
    action()
  end
end

local function noticeOf(self: Panel): toolbar.Notice?
  local shown, snack = fade(self), self.snack

  if shown == nil or snack == nil then
    return nil
  end

  return {
    message = snack.message,
    isError = snack.isError,
    opacity = math.clamp(shown, 0, 1),
    action = if snack.action
      then {
        label = snack.actionLabel or "",
        run = function()
          run(snack)
        end,
      }
      else nil,
  }
end

-- `title` is nil on the home screen.
function M.header(self: Panel, title: string?, onBack: () -> (), hasCards: boolean): UiNode
  local isHome = title == nil

  return ui.row({ key = "header", height = M.height(), align = "center" }, {
    if title then heading(title, onBack) else brand(self),
    ui.spacer({ key = "gap", flexGrow = 1 }),
    toolbar.draw({
      board = self.board,
      notice = noticeOf(self),
      width = self.width,
      fontSize = style.TYPE.dense,
      gap = style.SPACE.sm,
      buttons = if isHome then homeButtons(self, hasCards) else {},
      arrange = if isHome
        then {
          onAdd = function()
            context.go(self, "add")
          end,
          onReset = function()
            arrange.reset(self)
          end,
        }
        else nil,
    }),
  })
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
  local shown, snack = fade(self), self.snack

  if shown == nil or snack == nil then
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

  if snack.action then
    table.insert(
      children,
      kit.button("undo", snack.actionLabel or "", "arrow-back-up", "ghost", function()
        run(snack)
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
