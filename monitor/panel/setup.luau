--!strict
-- What a card has of its own, and the cards that can come back.

local arrangements = require("../lib/arrangement.luau")
local cards = require("./cards.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local LABEL = 90

local M = {}

local function choice(name: string, current: string?, onChange: (value: string?) -> ()): UiNode
  local values = arrangements.CHOICES[name]
  local options: { UiSegmentedOption } = { { label = noctalia.tr("setup.default"), value = "" } }

  for i, value in values do
    options[i + 1] =
      { label = noctalia.tr(if name == "color" then `setup.{value}` else `settings.{name}.{value}`), value = value }
  end

  return ui.row({ key = name, gap = style.SPACE.md, align = "center" }, {
    text.cell(style.text(LABEL), "start", text.value(noctalia.tr(`setup.{name}`))),
    ui.segmented({
      key = "options",
      options = options,
      selectedIndex = table.find(values, current or "") or 0,
      onChange = function(_, value)
        onChange(if value == "" then nil else value)
      end,
    }),
  })
end

-- `preview` is the card as the grid has it.
function M.card(
  choices: { string },
  look: arrangements.Look,
  preview: UiNode,
  width: number,
  onChange: (name: string, value: string?) -> ()
): UiNode
  local own: { [string]: string? } = look :: any
  local rows: { UiNode } = {}

  for i, name in choices do
    rows[i] = choice(name, own[name], function(value)
      onChange(name, value)
    end)
  end

  return ui.column({ key = "setup", width = width, gap = style.GAP.block }, {
    ui.row({ key = "preview", width = width, justify = "center" }, { preview }),
    style.card({ key = "choices", width = width }, rows),
  })
end

function M.add(ids: { string }, width: number, onAdd: (id: string) -> ()): UiNode
  local buttons: { UiNode } = {}

  for i, id in ids do
    buttons[i] = ui.button({
      key = id,
      text = noctalia.tr(id),
      glyph = cards.kind(id).glyph,
      variant = "outline",
      controlSize = "md",
      fontSize = style.TYPE.caption,
      flexGrow = 1,
      onClick = function()
        onAdd(id)
      end,
    })
  end

  return ui.row({ key = "add", width = width, gap = style.GAP.block }, buttons)
end

return table.freeze(M)
