--!strict
-- A setting on its line: a name, a detail below it, and its control at the end. The control goes below when the text is
-- large.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

local SPACE = style.SPACE
local SELECT, SWITCH = 150, 40

local M = { SELECT = SELECT }

function M.draw(key: string, detail: string?, control: UiNode, taken: number, width: number): UiNode
  local isStacked = style.isTextLarge() and taken > SWITCH
  local room = if isStacked then width else width - taken - SPACE.md

  local children = {
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr(`setting.{key}`), { key = "title", maxWidth = room }),
      label.quiet(detail or "", { key = "detail", maxWidth = room, maxLines = 2, visible = detail ~= nil }),
    }),
    ui.column({ key = "control", width = if isStacked then width else taken, align = "stretch" }, { control }),
  }

  if isStacked then
    return ui.column({ key = key, gap = SPACE.xs, align = "start" }, children)
  end

  return ui.row({ key = key, minHeight = style.CONTROL.sm, gap = SPACE.md, align = "center" }, children)
end

-- `position` is nil for a value that is not in the list.
function M.select(labels: { string }, position: number?, onPick: (number) -> ()): UiNode
  return ui.select({
    options = labels,
    selectedIndex = if position then position - 1 else -1,
    placeholder = noctalia.tr("unknown"),
    controlSize = "sm",
    onChange = function(index)
      local picked = (tonumber(index) or -1) + 1

      if labels[picked] and picked ~= position then
        onPick(picked)
      end
    end,
  })
end

function M.switch(key: string, isOn: boolean, width: number, onChange: (boolean) -> ()): UiNode
  local toggle = ui.toggle({
    checked = isOn,
    onChange = function(checked)
      onChange(checked == "true")
    end,
  })

  return M.draw(key, noctalia.tr(`detail.{key}`), ui.row({ justify = "end" }, { toggle }), SWITCH, width)
end

-- With a rule between them.
function M.list(fields: { UiNode }): UiNode
  local children: { UiNode } = {}

  for i, field in fields do
    if i > 1 then
      table.insert(children, ui.separator({ key = `rule{i}` }))
    end

    table.insert(children, field)
  end

  return ui.column({ key = "fields", gap = SPACE.sm, align = "stretch" }, children)
end

return table.freeze(M)
