--!strict
-- The page for what is seldom needed: what `neko doctor` finds, the password of the admin, the settings and the logs.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local room = require("../lib/room.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local ROW, GLYPH, RADIUS = 48, 18, 8

local M = {}

local function check(found: room.Check, width: number): UiNode
  local words = width - GLYPH - style.GAP.block
  local bad = if found.isOptional then "secondary" else "error"

  return ui.row({ key = found.name, gap = style.GAP.block, align = "start" }, {
    ui.glyph({
      key = "mark",
      name = if found.isOk then "circle-check" elseif found.isOptional then "info-circle" else "circle-x",
      size = GLYPH,
      color = if found.isOk then style.ON else bad,
    }),
    ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr(`checks.{string.lower((string.gsub(found.name, "%.", "_")))}`), {
        key = "name",
        maxWidth = words,
      }),
      label.quiet(found.detail, { key = "detail", maxWidth = words, maxLines = 4, visible = not found.isOk }),
    }),
  })
end

local function diagnosis(view: views.View): UiNode
  local current = view.room
  local width = style.inside(view.width)
  local children = {
    label.value(noctalia.tr("checks.title"), { key = "title", fontWeight = "semibold" }),
  }

  if current.diagnosis == nil then
    table.insert(children, label.quiet(noctalia.tr("checks.running"), { key = "running", maxWidth = width }))
    return style.card("diagnosis", children)
  end

  for _, found in current.diagnosis.checks do
    table.insert(children, check(found, width))
  end

  if current.diagnosis.fix then
    table.insert(children, ui.separator({ key = "line" }))
    table.insert(children, label.quiet(noctalia.tr("checks.firewall"), { key = "why", maxWidth = width, maxLines = 4 }))
    table.insert(
      children,
      ui.button({
        key = "fix",
        glyph = if view.copied == "fix" then "check" else "copy",
        text = noctalia.tr(if view.copied == "fix" then "copied" else "checks.copy"),
        variant = "outline",
        controlSize = "sm",
        fontSize = style.TYPE.dense,
        contentAlign = "center",
        onClick = function()
          view.handlers.copy("fix")
        end,
      })
    )
  end

  return style.card("diagnosis", children)
end

local function action(key: string, glyph: string, width: number, onClick: () -> ()): UiNode
  local padding = style.GAP.icon
  local words = width - GLYPH - style.GAP.block

  return lit.on(
    key,
    ui.row({
      key = key,
      width = width + 2 * padding,
      height = style.text(ROW),
      paddingH = padding,
      gap = style.GAP.block,
      radius = style.softened(RADIUS),
      align = "center",
      translateX = -padding,
      onClick = onClick,
    }, {
      ui.glyph({ key = "glyph", name = glyph, size = GLYPH, color = "on_surface_variant" }),
      ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
        label.value(noctalia.tr(`tools.{key}.title`), { key = "title", maxWidth = words }),
        label.quiet(noctalia.tr(`tools.{key}.detail`), { key = "detail", maxWidth = words }),
      }),
    })
  )
end

local function actions(view: views.View): UiNode
  local width = style.inside(view.width)
  local handlers = view.handlers
  local children = {
    action("admin", if view.copied == "admin" then "check" else "key", width, function()
      handlers.copy("admin")
    end),
    action("conf", "file-text", width, handlers.edit),
  }

  if view.room.state == "on" then
    table.insert(
      children,
      action("apply", "refresh", width, function()
        handlers.show(nil)
        handlers.send("up", view.room.image)
      end)
    )
    table.insert(
      children,
      action("logs", "terminal-2", width, function()
        handlers.send("logs")
      end)
    )
  end

  return style.card("actions", children, 0)
end

function M.draw(view: views.View): { UiNode }
  return { diagnosis(view), actions(view) }
end

return table.freeze(M)
