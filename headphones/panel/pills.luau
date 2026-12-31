--!strict
-- One of a few, side by side on a common track. It sits on a card or on a block of color.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")

export type Pill = { value: string, name: string, glyph: string? }

export type Pills = {
  key: string,
  pills: { Pill },
  picked: string?,
  width: number,
  ink: string, -- what can be read on what is below
  paper: string?, -- the color below, when the picked one is to be cut out of the ink
  onPick: (value: string) -> (),
}

local HEIGHT, PADDING, GLYPH = 28, 3, 16
local TRACK, PICKED = 0.1, 0.14 -- of the ink

local M = {}

function M.draw(track: Pills): UiNode
  local height = style.text(HEIGHT)
  local width = (track.width - 2 * PADDING) / #track.pills
  local nodes: { UiNode } = {}

  for i, pill in track.pills do
    local isPicked = pill.value == track.picked
    local ink = if isPicked and track.paper then track.paper else track.ink
    local fill = if track.paper then track.ink else `{track.ink}/{PICKED}`
    -- A name that no longer fits beside the others is in the tooltip.
    local isShort = pill.glyph ~= nil and style.isTextLarge()

    local node = ui.row({
      key = pill.value,
      width = width,
      height = height,
      radius = style.round(height),
      fill = if isPicked then fill else `{track.ink}/0`,
      align = "center",
      justify = "center",
      tooltip = if isShort then pill.name else nil,
      onClick = function()
        if not isPicked then
          track.onPick(pill.value)
        end
      end,
    }, {
      if isShort
        then ui.glyph({ key = "glyph", name = pill.glyph :: string, size = GLYPH, color = ink })
        else label.value(pill.name, {
          key = "name",
          fontSize = style.TYPE.dense,
          fontWeight = if isPicked then "semibold" else "normal",
          color = ink,
          maxWidth = width - PADDING,
        }),
    })

    nodes[i] = if isPicked then node else lit.on(`{track.key}:{pill.value}`, node, { fill = `{track.ink}/{TRACK}` })
  end

  return ui.row({
    key = track.key,
    width = track.width,
    padding = PADDING,
    radius = style.round(height + 2 * PADDING),
    fill = `{track.ink}/{TRACK}`,
  }, nodes)
end

return table.freeze(M)
