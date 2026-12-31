--!strict
-- The small parts that several pages share: buttons, choices, fields, and text of a program.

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

local CODE_PADDING, INDENT = 8, 14
local NAME = 0.4 -- of a pair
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

-- One of several, with the shell's own look for the chosen one.
function M.choice(key: string, words: string, isChosen: boolean, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    text = words,
    variant = "ghost",
    selected = isChosen,
    controlSize = "sm",
    fontSize = style.TYPE.dense,
    contentAlign = "center",
    onClick = onClick,
  })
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
        { key = "name", fontFamily = style.FONT, fontSize = style.TYPE.mini, color = "primary" }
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

-- A name, and what it stands for at the other end. `width` is of both.
function M.pair(name: string, value: string, width: number, color: string?): UiNode
  local least = width * NAME

  return ui.row({ key = name, width = width, gap = style.GAP.icon, align = "center" }, {
    label.quiet(name, { key = "name", maxWidth = least }),
    M.space(),
    label.value(value, {
      key = "value",
      fontFamily = style.FONT,
      fontSize = style.TYPE.dense,
      color = color,
      maxWidth = width - least - style.GAP.icon,
    }),
  })
end

-- Lines of a program or of an answer, which scroll.
function M.code(key: string, lines: { pretty.Line }, width: number, height: number): UiNode
  local children: { UiNode } = {}
  local room = width - 2 * CODE_PADDING - tokens.SCROLL_GUTTER

  for i, line in lines do
    children[i] = codeLine(line, i, room)
  end

  return ui.column({
    key = key,
    width = width,
    height = height,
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

-- A page with nothing in it: what it is for, and how to begin.
function M.empty(glyph: string, title: string, detail: string, width: number, height: number, action: UiNode?): UiNode
  local size = 36

  return ui.column({
    key = "empty",
    width = width,
    height = height,
    gap = style.GAP.block,
    align = "center",
    justify = "center",
  }, {
    ui.glyph({ key = "glyph", name = glyph, size = size, color = "on_surface_variant" }),
    label.value(title, { key = "title", fontSize = style.TYPE.title, fontWeight = "semibold", maxWidth = width }),
    label.quiet(detail, { key = "detail", maxWidth = width * 0.8, maxLines = 3, textAlign = "center" }),
    action :: any,
  })
end

return table.freeze(M)
