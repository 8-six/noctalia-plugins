--!strict
-- Layers drawn on top of each other. The host only has rows and columns, so each layer sits beside
-- the previous one and is moved back over it.

local M = {}

-- The host gives the pointer to the top node under it, even one that does nothing with it. So a layer
-- is as large as what it draws: one that covered the rest would leave everything below it deaf.
local function placedAt(layer: UiNode, key: string, used: number): UiNode
  local props = table.clone(layer.props)
  -- A layer keeps its node when others come and go, or the pointer over it would start again.
  props.key = key
  props.translateX = (props.translateX or 0) - used
  local placed = table.clone(layer) -- the same drawing may be on screen in several frames
  placed.props = props

  return placed
end

function M.new(width: number, height: number, layers: { UiNode }, key: string?): UiNode
  local placed = table.create(#layers) :: { UiNode }
  local used = 0

  for i, layer in layers do
    local own = layer.props.width
    local layerKey = `layer:{layer.props.key or i}`

    if type(own) == "number" and layer.props.height then
      placed[i] = placedAt(layer, layerKey, used)
      used += own
    else
      -- What sizes itself needs a box, to know how far the next layer goes back.
      placed[i] = ui.row(
        { key = layerKey, width = width, height = height, align = "start", translateX = -used },
        { layer }
      )
      used += width
    end
  end

  return ui.row({ key = key, width = width, height = height, gap = 0, align = "start" }, placed)
end

-- A child moved from the layer's top-left corner.
function M.at(x: number, y: number, node: UiNode): UiNode
  node.props.translateX = x
  node.props.translateY = y

  return node
end

return table.freeze(M)
