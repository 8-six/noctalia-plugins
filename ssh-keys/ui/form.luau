--!strict
-- What the pages with fields are made of.

local label = require("../shared/label.luau")
local link = require("../shared/link.luau")
local style = require("./style.luau")

local SWITCH = 40

export type Link = { words: string, onClick: () -> () }

local M = {}

-- A card with a name, how many there are, and something to do at the end.
function M.card(key: string, title: string, count: number?, action: Link?, children: { UiNode }): UiNode
  local top: { UiNode } = {
    label.value(title, { key = "words", fontWeight = "semibold" }),
    label.quiet(tostring(count or ""), { key = "count", visible = count ~= nil }),
    ui.spacer({ key = "room", flexGrow = 1 }),
  }

  if action then
    table.insert(top, link.draw(`{key}:action`, action.words, action.onClick))
  end

  local all: { UiNode } = { ui.row({ key = "title", gap = style.GAP.icon, align = "center" }, top) }
  table.move(children, 1, #children, 2, all)

  return style.card(key, all, style.GAP.icon)
end

-- `problem` stands below the field in the color of an error, and `hint` does in a quiet one.
function M.field(key: string, name: string, control: UiNode, width: number, problem: string?, hint: string?): UiNode
  local below = problem or hint

  return ui.column({ key = key, width = width, gap = style.SPACE.xs, align = "stretch" }, {
    label.quiet(name, { key = "name", maxWidth = width }),
    control,
    label.quiet(below or "", {
      key = "below",
      color = if problem then "error" else nil,
      fontSize = style.TYPE.mini,
      maxWidth = width,
      maxLines = 3,
      visible = below ~= nil,
    }),
  })
end

-- `id` tells one draft from the next, since a field keeps its text.
function M.input(
  id: string,
  value: string,
  placeholder: string?,
  onChange: (string) -> (),
  onSubmit: (() -> ())?
): UiNode
  return ui.input({
    key = `input:{id}`,
    value = value,
    placeholder = placeholder,
    controlSize = "sm",
    onChange = onChange,
    onSubmit = if onSubmit
      then function()
        onSubmit()
      end
      else nil,
  })
end

-- A select always shows one of its options, so the placeholder is one until something is picked.
function M.select(
  options: { string },
  picked: number?,
  placeholder: string,
  width: number,
  onPick: (number) -> ()
): UiNode
  local shown, offset = options, 0

  if picked == nil then
    shown, offset = table.clone(options), 1
    table.insert(shown, 1, placeholder)
  end

  return ui.select({
    key = if picked then "select" else "empty",
    options = shown,
    selectedIndex = if picked then picked - 1 else 0,
    controlSize = "sm",
    width = width,
    onChange = function(index)
      local position = (tonumber(index) or 0) + 1 - offset

      if position > 0 then
        onPick(position)
      end
    end,
  })
end

function M.switch(key: string, isOn: boolean, width: number, onChange: (boolean) -> ()): UiNode
  local room = width - SWITCH - style.GAP.block

  return ui.row({ key = key, gap = style.GAP.block, align = "center" }, {
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr(`choices.{key}.title`), { key = "title", maxWidth = room }),
      label.quiet(noctalia.tr(`choices.{key}.detail`), { key = "detail", maxWidth = room, maxLines = 2 }),
    }),
    ui.toggle({
      key = "switch",
      checked = isOn,
      onChange = function(value)
        onChange(tostring(value) == "true")
      end,
    }),
  })
end

-- The button that ends a page.
function M.main(key: string, glyph: string, words: string, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    text = words,
    variant = "primary",
    controlSize = "md",
    contentAlign = "center",
    onClick = onClick,
  })
end

function M.side(key: string, glyph: string, words: string, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    text = words,
    variant = "outline",
    controlSize = "sm",
    fontSize = style.TYPE.dense,
    contentAlign = "center",
    flexGrow = 1,
    onClick = onClick,
  })
end

return table.freeze(M)
