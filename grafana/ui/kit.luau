--!strict
-- Form parts and small controls. Fields keep their label, hint and error in the same place, so a
-- message never moves what is below it more than one line.

local style = require("./style.luau")
local tokens = require("../lib/tokens.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local EDITOR_PADDING = SPACE.xs
local CHARACTER = 0.54 -- of the font size, on average
local CHOICE_PADDING, CHOICE_GLYPH = 2 * SPACE.md, tokens.TYPE.body + SPACE.sm -- inside the host's button
local BADGE = 2 * style.CONTROL.sm

export type Option = { value: string, label: string, glyph: string? }
type Variant = "default" | "primary" | "secondary" | "destructive" | "outline" | "ghost"

local M = { BANNER_HEIGHT = style.CONTROL.md + 2 * SPACE.sm } -- with buttons in it, and the same without

function M.caption(content: string, color: string?, width: number?): UiNode
  return ui.label({
    text = content,
    fontSize = TYPE.mini,
    color = color or "on_surface_variant",
    maxWidth = width,
    maxLines = 3,
  })
end

-- A titled group of fields.
function M.section(title: string?, children: { UiNode }, width: number?): UiNode
  local content: { UiNode } = {}

  if title then
    table.insert(
      content,
      ui.label({
        key = "title",
        text = title,
        fontSize = TYPE.body,
        fontWeight = "semibold",
      })
    )
  end

  table.move(children, 1, #children, #content + 1, content)

  return ui.column({
    key = title,
    width = width,
    gap = SPACE.md,
    padding = SPACE.lg,
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
    align = "stretch",
  }, content)
end

-- `problem` replaces the hint while it is there.
function M.field(label: string, control: UiNode, hint: string?, problem: string?, width: number?): UiNode
  local children = {
    ui.label({
      key = "label",
      text = label,
      fontSize = TYPE.caption,
      fontWeight = "medium",
      color = if problem then "error" else "on_surface_variant",
      maxWidth = width,
      maxLines = 1,
    }),
    control,
  }

  if problem or hint then
    table.insert(
      children,
      ui.row(
        { key = "hint", gap = SPACE.xs, align = "center" },
        if problem
          then {
            ui.glyph({ name = "alert-circle", size = style.GLYPH.xs, color = "error" }),
            M.caption(problem, "error", if width then width - style.GLYPH.xs - SPACE.xs else nil),
          }
          else { M.caption(hint or "", nil, width) }
      )
    )
  end

  return ui.column({ key = `field:{label}`, width = width, gap = SPACE.sm, align = "stretch" }, children)
end

function M.columns(children: { UiNode }): UiNode
  return ui.row({ gap = SPACE.md, align = "start" }, children)
end

function M.input(
  key: string,
  value: string?,
  placeholder: string?,
  onChange: (string) -> (),
  extra: UiInputProps?
): UiNode
  local props: UiInputProps = if extra then table.clone(extra) else {}
  props.key, props.value, props.placeholder, props.onChange = key, value or "", placeholder, onChange
  props.controlSize = props.controlSize or "md"

  return ui.input(props)
end

-- A box for code. The host rounds an input in proportion to its height, so a tall one would look like
-- a pill: the frame is ours.
function M.editor(
  key: string,
  value: string?,
  placeholder: string,
  height: number,
  hasProblem: boolean,
  onChange: (string) -> (),
  onSubmit: () -> ()
): UiNode
  local input = M.input(key, value, placeholder, onChange, {
    multiline = true,
    height = height - 2 * EDITOR_PADDING,
    frameVisible = false,
    onSubmit = function(_: string)
      onSubmit()
    end,
  })

  return ui.column({
    key = `editor:{key}`,
    height = height,
    padding = EDITOR_PADDING,
    align = "stretch",
    radius = style.radius(style.RADIUS.md),
    fill = "surface_container",
    border = if hasProblem then "error" elseif style.hasInputBorders() then "outline_variant" else nil,
  }, { input })
end

-- With nothing chosen the host shows the first option as if it were, so then the placeholder is one.
function M.select(
  key: string,
  options: { Option },
  selected: string?,
  placeholder: string,
  onPick: (string) -> ()
): UiNode
  local labels = table.create(#options + 1) :: { string }
  local selectedIndex: number? = nil

  for i, option in options do
    labels[i] = option.label

    if option.value == selected then
      selectedIndex = i - 1
    end
  end

  local offset = 0

  if selectedIndex == nil then
    table.insert(labels, 1, placeholder)
    selectedIndex, offset = 0, 1
  end

  return ui.select({
    key = key,
    options = labels,
    selectedIndex = selectedIndex,
    placeholder = placeholder,
    controlSize = "md",
    onChange = function(index)
      local option = options[(tonumber(index) or -1) + 1 - offset]

      if option then
        onPick(option.value)
      end
    end,
  })
end

function M.toggle(label: string, isOn: boolean, onChange: (boolean) -> ()): UiNode
  return ui.row({ key = `toggle:{label}`, gap = SPACE.md, align = "center" }, {
    ui.toggle({
      checked = isOn,
      onChange = function(value)
        onChange(value == "true")
      end,
    }),
    ui.label({ text = label, fontSize = TYPE.body, flexGrow = 1 }),
  })
end

-- The host puts 4 px between an icon and its text, and a space brings that to about 8.
function M.besideGlyph(label: string, glyph: string?): string
  return if glyph then ` {label}` else label
end

-- Buttons to pick from, with the chosen ones selected. They wrap by their estimated width.
-- `ui.segmented` always glues its parts together, so no form uses it.
function M.choices(
  key: string,
  options: { Option },
  isOn: (string) -> boolean,
  onPick: (string) -> (),
  width: number
): UiNode
  local rows: { UiNode } = {}
  local row: { UiNode } = {}
  local used = 0

  local function wrap()
    if #row > 0 then
      table.insert(rows, ui.row({ key = `row{#rows}`, gap = SPACE.sm, align = "center" }, row))
      row, used = {}, 0
    end
  end

  for i, option in options do
    local size = (utf8.len(option.label) or #option.label) * CHARACTER * style.text(tokens.TYPE.body)
      + CHOICE_PADDING
      + (if option.glyph then CHOICE_GLYPH else 0)

    if used + size > width then
      wrap()
    end

    used += size + SPACE.sm

    table.insert(
      row,
      ui.button({
        key = `{key}{i}`,
        text = M.besideGlyph(option.label, option.glyph),
        glyph = option.glyph,
        variant = "outline",
        selected = isOn(option.value),
        controlSize = "md",
        onClick = function()
          onPick(option.value)
        end,
      })
    )
  end

  wrap()
  local height = #rows * (style.CONTROL.md + SPACE.sm) - SPACE.sm

  return ui.column({ key = key, height = height, gap = SPACE.sm, align = "start" }, rows)
end

-- One of `options`.
function M.choice(key: string, options: { Option }, selected: string?, onPick: (string) -> (), width: number): UiNode
  return M.choices(key, options, function(value)
    return value == selected
  end, onPick, width)
end

-- What a scrolling column leaves for its content when nothing stands beside it. The panel cuts what
-- goes past its own margin, so the bar cannot be there.
function M.scrollRoom(width: number): number
  return width - tokens.SCROLL_GUTTER
end

-- A scrolling column with `width` for its content, whose left edge is where the column is put. The bar
-- shows to the right of it, so what stands beside needs a gap.
function M.scroll(key: string, width: number, gap: number, children: { UiNode }, revealKey: string?): UiNode
  local inset = tokens.SCROLL_INSET.x
  local room = width + tokens.SCROLL_GUTTER

  return ui.column({ key = key, width = room, flexGrow = 1, align = "start" }, {
    ui.column({
      key = "view",
      width = room + 2 * inset,
      flexGrow = 1,
      align = "stretch",
      translateX = -inset,
    }, {
      ui.scroll({ key = "scroll", flexGrow = 1, gap = gap, revealKey = revealKey }, children),
    }),
  })
end

function M.button(
  key: string,
  label: string,
  glyph: string?,
  variant: Variant,
  onClick: () -> (),
  isEnabled: boolean?
): UiNode
  return ui.button({
    key = key,
    text = M.besideGlyph(label, glyph),
    glyph = glyph,
    variant = variant,
    controlSize = "md",
    enabled = isEnabled ~= false,
    onClick = onClick,
  })
end

function M.iconButton(key: string, glyph: string, tooltip: string, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    variant = "ghost",
    controlSize = "sm",
    tooltip = tooltip,
    onClick = onClick,
  })
end

function M.banner(
  key: string,
  content: string,
  glyph: string,
  color: string,
  width: number,
  actions: { UiNode }?
): UiNode
  local children = {
    ui.glyph({ name = glyph, color = color }),
    ui.label({ text = content, fontSize = TYPE.caption, flexGrow = 1, maxLines = 3 }),
  }

  for _, action in actions or {} do
    table.insert(children, action)
  end

  return ui.row({
    key = key,
    width = width,
    minHeight = M.BANNER_HEIGHT,
    gap = SPACE.sm,
    align = "center",
    paddingH = SPACE.md,
    paddingV = SPACE.sm,
    radius = style.radius(style.RADIUS.lg),
    fill = if string.sub(color, 1, 1) == "#" then color .. "24" else `{color}/0.14`,
  }, children)
end

-- A centered invitation: what is missing and what to do.
function M.empty(glyph: string, title: string, detail: string, action: UiNode?, width: number): UiNode
  local children = {
    ui.row({
      width = BADGE,
      height = BADGE,
      radius = style.round(BADGE),
      fill = "primary/0.14",
      align = "center",
      justify = "center",
    }, {
      ui.glyph({ name = glyph, size = style.GLYPH.xl, color = "primary" }),
    }),
    ui.label({ text = title, fontSize = TYPE.title, fontWeight = "bold" }),
    ui.label({
      text = detail,
      fontSize = TYPE.body,
      color = "on_surface_variant",
      textAlign = "center",
      maxWidth = width - 4 * SPACE.xl,
      maxLines = 3,
    }),
  }

  if action then
    table.insert(children, action)
  end

  return ui.column({
    key = "empty",
    width = width,
    gap = SPACE.md,
    paddingV = 2 * SPACE.xl,
    align = "center",
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
  }, children)
end

return table.freeze(M)
