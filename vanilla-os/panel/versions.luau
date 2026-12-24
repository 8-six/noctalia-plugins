--!strict
-- The version in use, with the way back to the one in the other partition.

local actions = require("../lib/actions.luau")
local line = require("./line.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local BACK_WIDTH, OTHER_WIDTH = 112, 104 -- of the longest translations

-- What the other partition holds, in the phases that change it or start from it.
local OTHER: { [snapshot.Phase]: string? } = {
  installing = "versions.next",
  ready = "versions.next",
  previous = "versions.newer",
  switching = "versions.newer",
}

local M = {}

function M.draw(current: snapshot.Snapshot, width: number, canAsk: boolean, onBack: () -> ()): UiNode?
  local version = current.version

  if version == nil then
    return nil
  end

  local other = snapshot.otherRoot(version)
  local trailing: UiNode? = nil
  local trailingWidth = style.text(BACK_WIDTH)
  local otherKey = OTHER[current.phase]

  if actions.has(current.phase, "back") then
    trailing = ui.button({
      key = "back",
      text = noctalia.tr("versions.back", { root = other }),
      variant = "outline",
      controlSize = "sm",
      enabled = canAsk,
      onClick = onBack,
    })
  elseif otherKey then
    trailingWidth = style.text(OTHER_WIDTH)
    trailing = ui.label({
      key = "other",
      text = noctalia.tr(otherKey, { root = other }),
      fontSize = style.TYPE.mini,
      color = "tertiary",
      maxWidth = trailingWidth,
      maxLines = 2,
    })
  end

  return style.card("versions", {
    line.draw({
      key = "version",
      badge = line.badge("primary", ui.label({ text = version.root, fontWeight = "bold", color = "on_primary" })),
      title = noctalia.tr("versions.in_use"),
      detail = text.version(version),
      trailing = trailing,
      trailingWidth = trailingWidth,
    }, width - 2 * style.SPACE.lg),
  })
end

return table.freeze(M)
