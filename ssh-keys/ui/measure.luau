--!strict
-- About how high a tree gets. The host tells nobody, and a panel has to know when it does not fit the screen.

local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

local LINE = 1.4 -- of the size of the letters

local M = {}

local function leaf(node: UiNode): number
  local props = node.props

  if props.visible == false then
    return 0
  elseif node.type == "label" then
    return shell.text((props.fontSize or tokens.TYPE.body) * LINE)
  elseif node.type == "glyph" then
    return props.size or 16
  elseif node.type == "separator" then
    return 1
  elseif node.type == "button" or node.type == "input" or node.type == "select" then
    return (tokens.CONTROL :: any)[props.controlSize or "md"]
  end

  return 24
end

function M.height(node: UiNode): number
  local props, children = node.props, node.children or {}
  local height = 0

  if props.height then
    return props.height
  elseif node.type ~= "row" and node.type ~= "column" then
    return leaf(node)
  end

  for _, child in children do
    local own = M.height(child)
    height = if node.type == "row" then math.max(height, own) else height + own
  end

  if node.type == "column" then
    height += math.max(0, #children - 1) * (props.gap or 0)
  end

  return math.max(props.minHeight or 0, height + 2 * (props.paddingV or props.padding or 0))
end

return table.freeze(M)
