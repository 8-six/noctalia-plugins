--!strict
-- The version in use, with the way back to the one in the other partition.

local actions = require("../lib/actions.luau")
local label = require("../ui/label.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")

local ENDING = 120 -- of the longest translations

-- What the other partition holds, in the phases that change it or start from it.
local OTHER: { [snapshot.Phase]: string? } = {
  installing = "versions.next",
  ready = "versions.next",
  previous = "versions.newer",
  switching = "versions.newer",
}

local M = {}

function M.draw(current: snapshot.Snapshot, inside: number, canAsk: boolean, onBack: () -> ()): UiNode?
  local version = current.version

  if version == nil then
    return nil
  end

  local other = snapshot.otherRoot(version)
  local otherKey = OTHER[current.phase]
  -- The button no longer fits beside the date when the text is large.
  local isStacked = style.isTextLarge()
  local width = if isStacked then inside else ENDING
  local children = {
    label.quiet(
      text.version(version),
      { key = "installed", maxWidth = if isStacked then inside else inside - width - style.SPACE.md }
    ),
    ui.spacer({ key = "room", flexGrow = 1 }),
  }

  if actions.has(current.phase, "back") then
    table.insert(
      children,
      ui.button({
        key = "back",
        text = noctalia.tr("versions.back", { root = other }),
        fontSize = style.TYPE.caption,
        variant = "outline",
        controlSize = "sm",
        enabled = canAsk,
        onClick = onBack,
      })
    )
  elseif otherKey then
    local words = noctalia.tr(otherKey, { root = other })
    table.insert(
      children,
      label.quiet(words, { key = "other", color = style.color("tertiary"), maxWidth = width, maxLines = 2 })
    )
  end

  return style.card({ key = "versions" }, {
    title.draw(noctalia.tr("versions.in_use"), {
      label.value(version.root, {
        key = "root",
        fontSize = style.TYPE.title,
        fontWeight = "bold",
        color = style.color("primary"),
      }),
    }),
    if isStacked
      then ui.column({ key = "version", gap = style.SPACE.sm }, children)
      else ui.row({ key = "version", align = "center" }, children),
  })
end

return table.freeze(M)
