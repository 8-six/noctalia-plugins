--!strict
-- Names and values, one per line.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

export type Fact = { name: string, value: string }

local LABEL = 110 -- what a name takes at least
local SHORT = 40 -- letters that are never cut

local M = {}

function M.draw(facts: { Fact }, width: number, height: number): { UiNode }
  local nodes: { UiNode } = {}

  for i, fact in facts do
    if i > 1 then
      table.insert(nodes, ui.box({ key = `line:{fact.name}`, width = width, height = 1, fill = style.TRACK }))
    end

    local room = width - style.text(LABEL) - 2 * style.SPACE.sm
    table.insert(
      nodes,
      ui.row({
        key = fact.name,
        width = width,
        height = style.text(height),
        paddingH = style.SPACE.sm,
        align = "center",
        tooltip = if #fact.value > SHORT then fact.value else nil,
      }, {
        label.quiet(fact.name, { key = "name" }),
        ui.spacer({ flexGrow = 1 }),
        label.value(fact.value, { key = "value", maxWidth = room }),
      })
    )
  end

  return nodes
end

return table.freeze(M)
