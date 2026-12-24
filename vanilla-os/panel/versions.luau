--!strict
-- The two system partitions: the version in use, and the other one with the way back to it.

local actions = require("../lib/actions.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local LETTER = style.CONTROL.sm

local M = {}

-- What the other partition holds, which changes when an update is written over it.
local function otherKey(phase: snapshot.Phase): string
  if phase == "ready" then
    return "versions.next"
  elseif phase == "previous" or phase == "switching" then
    return "versions.current"
  elseif phase == "installing" then
    return "versions.writing"
  end

  return "versions.previous"
end

local function row(
  letter: string,
  isInUse: boolean,
  title: string,
  detail: string?,
  trailing: UiNode?,
  width: number
): UiNode
  local lines = { ui.label({ key = "title", text = title, fontWeight = "medium", maxWidth = width, maxLines = 2 }) }

  if detail then
    table.insert(
      lines,
      ui.label({
        key = "detail",
        text = detail,
        fontSize = TYPE.mini,
        color = "on_surface_variant",
        maxWidth = width,
        maxLines = 1,
      })
    )
  end

  local children = {
    ui.column({
      key = "letter",
      width = LETTER,
      height = LETTER,
      radius = style.radius(style.RADIUS.lg),
      fill = if isInUse then "primary" else "surface_container_highest",
      align = "center",
      justify = "center",
    }, {
      ui.label({
        text = letter,
        fontWeight = "bold",
        color = if isInUse then "on_primary" else "on_surface_variant",
      }),
    }),
    ui.column({ key = "lines", flexGrow = 1, align = "start" }, lines),
  }

  if trailing then
    table.insert(children, trailing)
  end

  return ui.row({ key = letter, gap = SPACE.md, align = "center" }, children)
end

function M.draw(current: snapshot.Snapshot, width: number, canAsk: boolean, onBack: () -> ()): UiNode?
  local version = current.version

  if version == nil then
    return nil
  end

  local room = width - 2 * SPACE.lg - LETTER - SPACE.md
  local canGoBack = actions.has(current.phase, "back")
  local back = if canGoBack
    then ui.button({
      key = "back",
      text = text.action("back", current.phase),
      variant = "outline",
      controlSize = "sm",
      enabled = canAsk,
      onClick = onBack,
    })
    else nil

  return style.card("versions", {
    row(version.root, true, noctalia.tr("versions.in_use"), text.version(version), nil, room),
    row(
      if version.root == "A" then "B" else "A",
      false,
      noctalia.tr(otherKey(current.phase)),
      nil,
      back,
      if canGoBack then room / 2 else room
    ),
  })
end

return table.freeze(M)
