--!strict
-- Labels of one line, and cells that line them up.

local style = require("./style.luau")

local M = {}

-- `options` are the props that differ from a plain value.
function M.value(content: string, options: UiLabelProps?): UiNode
  local props: UiLabelProps = if options then table.clone(options) else {}
  props.text = content
  props.fontSize = props.fontSize or style.TYPE.caption
  props.maxLines = 1

  return ui.label(props)
end

-- What stands beside a value: a name, a unit, a detail.
function M.quiet(content: string, options: UiLabelProps?): UiNode
  local props: UiLabelProps = if options then table.clone(options) else {}
  props.color = props.color or "on_surface_variant"
  props.fontSize = props.fontSize or style.DENSE

  return M.value(content, props)
end

-- A row ignores the width of a label, so a box carries it and the label is cut there.
function M.cell(width: number, justify: "start" | "end", label: UiNode): UiNode
  label.props.maxWidth = width

  return ui.row({ width = width, align = "center", justify = justify }, { label })
end

return table.freeze(M)
