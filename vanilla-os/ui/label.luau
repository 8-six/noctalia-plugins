--!strict
-- Labels of one line. `value` is the usual text, and `quiet` stands beside one: a name, a unit, a detail.

local style = require("./style.luau")

local M = {}

-- `options` are the props that differ.
function M.value(content: string, options: UiLabelProps?): UiNode
  local props: UiLabelProps = if options then table.clone(options) else {}
  props.text = content
  props.fontSize = props.fontSize or style.TYPE.caption
  props.maxLines = props.maxLines or 1

  return ui.label(props)
end

function M.quiet(content: string, options: UiLabelProps?): UiNode
  local props: UiLabelProps = if options then table.clone(options) else {}
  props.color = props.color or "on_surface_variant"
  props.fontSize = props.fontSize or style.DENSE

  return M.value(content, props)
end

return table.freeze(M)
