--!strict
-- The small parts that several pages share: buttons, views, facts, fields, and text of a program.

local label = require("../shared/label.luau")
local pretty = require("../lib/pretty.luau")
local style = require("./style.luau")
local tokens = require("../shared/tokens.luau")

export type Button = {
  key: string,
  text: string?,
  glyph: string?,
  variant: ("default" | "primary" | "outline" | "ghost" | "destructive")?,
  tooltip: string?,
  isEnabled: boolean?,
  onClick: () -> (),
}

-- What a view of a page is chosen by, and what it is called.
export type View = { id: string, words: string }
export type Fact = { name: string, value: string, detail: string?, color: string? }

local CODE_PADDING, INDENT = 8, 14
local CODE_LINE = 18
local TITLE, TITLE_HEIGHT = 0.5, 20 -- of the width, and how high it is
local FACT, VALUE, LETTER = 24, 0.62, 7 -- the height of a fact, the most of its value, and what a letter takes about
local LIT = "primary/0.2"
local CHARACTER = 0.6 -- of the size of the font
local COLORS: { [string]: string } =
  { text = "on_surface", string = "tertiary", number = "secondary", mark = "on_surface_variant" }

local M = {}

function M.button(button: Button): UiNode
  return ui.button({
    key = button.key,
    text = button.text,
    glyph = button.glyph,
    variant = button.variant or "outline",
    controlSize = "sm",
    -- An icon alone is as large as the shell has it.
    fontSize = if button.text then style.TYPE.dense else nil,
    contentAlign = "center",
    tooltip = button.tooltip,
    enabled = button.isEnabled ~= false,
    onClick = button.onClick,
  })
end

-- What a page shows, of several. The chosen one has a frame: the color of the theme is for the main action.
function M.views(key: string, views: { View }, chosen: string, onChoose: (id: string) -> ()): UiNode
  local children: { UiNode } = {}

  for i, view in views do
    children[i] = M.button({
      key = view.id,
      text = view.words,
      variant = if view.id == chosen then "outline" else "ghost",
      onClick = function()
        onChoose(view.id)
      end,
    })
  end

  return ui.row({ key = key, align = "center" }, children)
end

-- An icon that shows something more under it, and stays pressed meanwhile.
function M.toggle(key: string, glyph: string, tooltip: string, isOn: boolean, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    variant = if isOn then "outline" else "ghost",
    controlSize = "sm",
    tooltip = tooltip,
    onClick = onClick,
  })
end

function M.icon(key: string, glyph: string, tooltip: string, onClick: () -> (), isEnabled: boolean?): UiNode
  return M.button({
    key = key,
    glyph = glyph,
    variant = "ghost",
    tooltip = tooltip,
    isEnabled = isEnabled,
    onClick = onClick,
  })
end

-- The name of a part, with a quiet detail beside it and what goes with it at the end.
function M.title(words: string, width: number, detail: string?, ending: { UiNode }?): UiNode
  local children: { UiNode } = {
    label.value(words, { key = "words", fontWeight = "semibold", maxWidth = width * TITLE }),
    label.quiet(detail or "", { key = "detail", maxWidth = width * TITLE, visible = detail ~= nil and detail ~= "" }),
    M.space(),
  }

  if ending then
    table.move(ending, 1, #ending, #children + 1, children)
  end

  return ui.row(
    { key = "title", minHeight = style.text(TITLE_HEIGHT), gap = style.SPACE.sm, align = "center" },
    children
  )
end

function M.row(key: string, children: { UiNode }): UiNode
  return ui.row({ key = key, gap = style.GAP.icon, align = "center" }, children)
end

function M.space(key: string?): UiNode
  return ui.spacer({ key = key or "space", flexGrow = 1 })
end

function M.field(key: string, name: string, control: UiNode, width: number, hint: string?): UiNode
  return ui.column({ key = key, width = width, gap = style.SPACE.xs, align = "stretch" }, {
    label.quiet(name, { key = "name", maxWidth = width }),
    control,
    label.quiet(hint or "", {
      key = "hint",
      fontSize = style.TYPE.mini,
      maxWidth = width,
      maxLines = 3,
      visible = hint ~= nil and hint ~= "",
    }),
  })
end

-- Content that scrolls in a page of this size. The scroll keeps a margin at its sides, so it starts further left.
function M.scroll(key: string, width: number, height: number, gap: number, children: { UiNode }): UiNode
  local inset = tokens.SCROLL_INSET

  return ui.column({
    key = key,
    width = width + 2 * inset.x,
    height = height + 2 * inset.y,
    align = "stretch",
    translateX = -inset.x,
    translateY = -inset.y,
  }, { ui.scroll({ key = "scroll", flexGrow = 1, gap = gap, align = "stretch" }, children) })
end

-- What the children of such a page have for sure. They are stretched over the room of the bar while it does not show.
function M.scrolled(width: number): number
  return width - tokens.SCROLL_GUTTER
end

local function codeLine(line: pretty.Line, position: number, width: number): UiNode
  local indent = line.indent * INDENT
  -- Every character of this font is as wide as the others.
  local taken = if line.name
    then style.text(style.TYPE.mini * CHARACTER * (utf8.len(line.name) or #line.name) + INDENT)
    else 0
  local children: { UiNode } = {}

  if line.name then
    table.insert(
      children,
      label.value(
        `{line.name}: `,
        { key = "name", fontFamily = style.FONT, fontSize = style.TYPE.mini, color = "on_surface_variant" }
      )
    )
  end

  table.insert(
    children,
    label.value(line.text, {
      key = "text",
      fontFamily = style.FONT,
      fontSize = style.TYPE.mini,
      color = COLORS[line.kind],
      maxWidth = math.max(INDENT, width - indent - taken),
    })
  )

  return ui.row({
    key = `line{position}`,
    minWidth = if line.isLit then width else nil,
    radius = style.softened(style.RADIUS.sm),
    fill = if line.isLit then LIT else nil,
    align = "center",
  }, {
    ui.row({ key = "indent", width = indent }),
    table.unpack(children),
  })
end

local function lettersOf(words: string): number
  return style.text((utf8.len(words) or #words) * LETTER)
end

-- Names at the left, and what each stands for right beside them.
function M.facts(key: string, width: number, names: number, facts: { Fact }): UiNode
  local rows: { UiNode } = {}
  local name = style.text(names)
  local room = width - name - style.SPACE.sm

  for i, fact in facts do
    local isAlone = fact.detail == nil or fact.detail == ""
    local value = if isAlone then room else math.min(room * VALUE, lettersOf(fact.value))

    rows[i] = ui.row({ key = `fact{i}`, minHeight = style.text(FACT), gap = style.SPACE.sm, align = "center" }, {
      label.cell(name, "start", label.quiet(fact.name)),
      label.value(fact.value, {
        key = "value",
        fontSize = style.TYPE.dense,
        color = fact.color,
        maxWidth = if isAlone then room else room * VALUE,
      }),
      label.quiet(fact.detail or "", {
        key = "detail",
        maxWidth = room - value - style.SPACE.sm,
        visible = not isAlone,
      }),
    })
  end

  return ui.column({ key = key, width = width, align = "stretch" }, rows)
end

function M.factsHeight(count: number): number
  return count * style.text(FACT)
end

-- Lines of a program or of an answer, as high as they need, which scroll when that is over `most`.
function M.code(key: string, lines: { pretty.Line }, width: number, most: number): UiNode
  local children: { UiNode } = {}
  local room = width - 2 * CODE_PADDING - tokens.SCROLL_GUTTER
  local wanted = math.max(1, #lines) * (style.text(CODE_LINE) + style.GAP.mark) + 2 * tokens.SCROLL_INSET.y

  for i, line in lines do
    children[i] = codeLine(line, i, room)
  end

  return ui.column({
    key = key,
    width = width,
    height = math.min(most, wanted),
    paddingH = CODE_PADDING - tokens.SCROLL_INSET.x,
    radius = style.softened(style.RADIUS.md),
    fill = style.TRACK,
    align = "stretch",
    clip = true,
  }, { ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.mark, align = "start" }, children) })
end

-- A field of many lines. The host rounds its own frame by the height, so the one of the kit stands around it.
function M.editor(
  key: string,
  value: string,
  example: string,
  width: number,
  height: number,
  onChange: (string) -> ()
): UiNode
  return ui.column({
    key = key,
    width = width,
    height = height,
    radius = style.softened(style.RADIUS.md),
    fill = style.TRACK,
    align = "stretch",
    clip = true,
  }, {
    ui.input({
      key = `input{height}`, -- it keeps the height that it began with
      value = value,
      placeholder = example,
      multiline = true,
      frameVisible = false,
      height = height,
      fontSize = style.TYPE.dense,
      onChange = onChange,
    }),
  })
end

-- What a page says while it has nothing else to show.
function M.note(key: string, words: string, width: number, color: string?): UiNode
  return label.quiet(words, { key = key, color = color, maxWidth = width, maxLines = 4 })
end

return table.freeze(M)
