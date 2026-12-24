--!strict
-- Layers drawn on top of each other. The host only has rows and columns, so each layer sits beside
-- the previous one and is moved back over it.

local M = {}

function M.new(width: number, height: number, layers: { UiNode }, key: string?): UiNode
  local placed = table.create(#layers) :: { UiNode }

  for i, layer in layers do
    -- A layer keeps its node when others come and go, or the pointer over it would start again.
    placed[i] = ui.row({
      key = `layer:{layer.props.key or i}`,
      width = width,
      height = height,
      align = "start",
      translateX = (1 - i) * width,
    }, { layer })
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
