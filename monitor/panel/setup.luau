--!strict
-- What a card has of its own, and the cards that can come back.

local arrangements = require("../lib/arrangement.luau")
local cards = require("./cards.luau")
local columns = require("../lib/columns.luau")
local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

local LABEL = 90
local ARROW, ARROW_GLYPH = 28, 14

local M = {}

-- The first one is always the one of the settings.
local function segments(
  name: string,
  values: { string },
  labelOf: (value: string) -> string,
  current: string?,
  onChange: (value: string?) -> ()
): UiNode
  local options: { UiSegmentedOption } = { { label = noctalia.tr("setup.default"), value = "" } }

  for i, value in values do
    options[i + 1] = { label = labelOf(value), value = value }
  end

  return ui.row({ key = name, gap = style.SPACE.md, align = "center" }, {
    label.cell(style.text(LABEL), "start", label.value(noctalia.tr(`setup.{name}`))),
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

local function choice(name: string, current: string?, onChange: (value: string?) -> ()): UiNode
  return segments(name, arrangements.CHOICES[name], function(value)
    return noctalia.tr(if name == "color" then `setup.{value}` else `settings.{name}.{value}`)
  end, current, onChange)
end

function M.disk(paths: { string }, current: string?, onChange: (path: string?) -> ()): UiNode
  return segments("disk", paths, function(path)
    return path
  end, current, onChange)
end

-- A click on a name shows or hides the column, and the arrows beside it move it, which the keyboard can do too.
function M.columns(chosen: columns.Choice, isUsual: boolean, onChange: (choice: columns.Choice?) -> ()): UiNode
  local groups: { UiNode } = {}

  for i, id in chosen.order do
    local function arrow(key: string, step: number): UiNode
      return ui.button({
        key = key,
        glyph = `chevron-{key}`,
        glyphSize = ARROW_GLYPH,
        width = ARROW,
        variant = "ghost",
        controlSize = "sm",
        tooltip = noctalia.tr(`list.{key}`),
        enabled = chosen.order[i + step] ~= nil,
        onClick = function()
          onChange({ order = columns.moved(chosen.order, id, i + step), hidden = chosen.hidden })
        end,
      })
    end

    groups[i] = ui.row({ key = id, align = "center" }, {
      arrow("left", -1),
      ui.button({
        key = "name",
        text = noctalia.tr(`column.{id}`),
        glyph = if chosen.hidden[id] then "eye-off" else "eye",
        fontSize = style.TYPE.caption,
        variant = if chosen.hidden[id] then "ghost" else "default",
        controlSize = "sm",
        onClick = function()
          onChange(columns.toggled(chosen, id))
        end,
      }),
      arrow("right", 1),
    })
  end

  table.insert(
    groups,
    ui.button({
      key = "usual",
      glyph = "restore",
      variant = "ghost",
      controlSize = "sm",
      tooltip = noctalia.tr("list.usual"),
      enabled = not isUsual,
      onClick = function()
        onChange(nil)
      end,
    })
  )

  return ui.row({ key = "columns", gap = style.SPACE.md, align = "center" }, {
    label.cell(style.text(LABEL), "start", label.value(noctalia.tr("list.columns"))),
    ui.row({ key = "groups", gap = style.SPACE.xs, align = "center" }, groups),
  })
end

-- `preview` is the card as the grid has it, and `more` the choices that only this card has.
function M.card(
  choices: { string },
  look: arrangements.Look,
  preview: UiNode,
  more: { UiNode },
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

  table.move(more, 1, #more, #rows + 1, rows)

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
