--!strict
-- The last line of the panel: the version in use, and the way back to the one in the other partition.

local actions = require("../lib/actions.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local GLYPH = 15
local ENDING = 130 -- of the longest translation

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

  local gap = style.SPACE.sm
  local other = snapshot.otherRoot(version)
  local otherKey = OTHER[current.phase]
  local ending: UiNode? = nil
  local taken = 0

  if actions.has(current.phase, "back") then
    ending = header.button("back", "history", noctalia.tr("versions.back", { root = other }), onBack, canAsk)
    taken = style.CONTROL.sm + gap
  elseif otherKey then
    taken = style.text(ENDING) + gap
    ending = label.quiet(noctalia.tr(otherKey, { root = other }), {
      key = "other",
      color = style.color("tertiary"),
      maxWidth = taken - gap,
      maxLines = 2,
    })
  end

  local children = {
    ui.glyph({ key = "glyph", name = "versions", size = GLYPH, color = "on_surface_variant" }),
    label.quiet(text.version(version), {
      key = "version",
      flexGrow = 1,
      maxWidth = width - 2 * style.SPACE.xs - GLYPH - gap - taken,
      maxLines = 2,
    }),
  }

  if ending then
    table.insert(children, ending)
  end

  return ui.row({
    key = "version",
    gap = gap,
    paddingH = style.SPACE.xs,
    minHeight = style.CONTROL.sm,
    align = "center",
  }, children)
end

return table.freeze(M)
