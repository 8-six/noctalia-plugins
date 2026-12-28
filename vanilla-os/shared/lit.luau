--!strict
-- What a click acts on answers the pointer with another color. The host draws that for its buttons only.

export type Look = { fill: string?, border: string? }

local lit: string? = nil
local redraw: () -> () = function() end

local M = {
  ROW = table.freeze({ fill = "on_surface/0.08" }) :: Look, -- over whatever is below
}

-- `invalidate` draws again. An entry has one panel, so it calls this once.
function M.start(invalidate: () -> ())
  redraw = invalidate
end

-- When the panel opens: the pointer may have left with the last one.
function M.clear()
  lit = nil
end

function M.isOn(id: string): boolean
  return lit == id
end

local function hearing(id: string): (string, string) -> ()
  return function(state, _key)
    if state == "true" then
      lit = id
    elseif lit == id then
      lit = nil
    else
      return -- the next one reported first
    end

    redraw()
  end
end

-- Gives a row, a column or a box that can be clicked its look under the pointer. `id` is one per panel.
function M.on(id: string, node: UiNode, look: Look?): UiNode
  local chosen: Look = look or M.ROW
  node.props.onHover = hearing(id)

  if lit == id then
    node.props.fill = chosen.fill or node.props.fill
    node.props.border = chosen.border or node.props.border
  end

  return node
end

return table.freeze(M)
