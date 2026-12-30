--!strict
-- Form parts and small controls. Fields keep their label, hint and error in the same place, so a
-- message never moves what is below it more than one line.

local style = require("./style.luau")
local tokens = require("../shared/tokens.luau")

export type Option = { value: string, label: string, glyph: string? }

type Variant = "default" | "primary" | "secondary" | "destructive" | "outline" | "ghost"

local SPACE, TYPE = style.SPACE, style.TYPE
local EDITOR_PADDING = SPACE.xs
local CHARACTER = 0.54 -- of the font size, on average
local CHOICE_PADDING, CHOICE_GLYPH = 2 * SPACE.md, tokens.TYPE.body + SPACE.sm -- inside the host's button
local TILE = 72
local EMPTY_BADGE = 2 * style.CONTROL.sm
local BADGE = 36

local M = { BADGE = BADGE, BANNER_HEIGHT = style.CONTROL.md + 2 * SPACE.sm } -- with buttons in it, and the same without

function M.caption(content: string, color: string?, width: number?): UiNode
  return ui.label({
    text = content,
    fontSize = TYPE.mini,
    color = color or "on_surface_variant",
    maxWidth = width,
    maxLines = 3,
  })
end

-- The square with an icon before a name.
function M.badge(glyph: string, fill: string, color: string): UiNode
  return ui.row({
    key = "badge",
    width = BADGE,
    height = BADGE,
    radius = style.radius(style.RADIUS.xl),
    fill = fill,
    align = "center",
    justify = "center",
  }, {
    ui.glyph({ name = glyph, size = style.GLYPH.lg, color = color }),
  })
end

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

local function labelWidth(option: Option): number
  return (utf8.len(option.label) or #option.label) * CHARACTER * style.text(tokens.TYPE.body)
    + CHOICE_PADDING
    + (if option.glyph then CHOICE_GLYPH else 0)
end

local function choiceButton(key: string, option: Option, isOn: boolean, onPick: (string) -> (), width: number?): UiNode
  return ui.button({
    key = key,
    width = width,
    text = M.besideGlyph(option.label, option.glyph),
    glyph = option.glyph,
    variant = "outline",
    selected = isOn,
    controlSize = "md",
    contentAlign = "center",
    onClick = function()
      onPick(option.value)
    end,
  })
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
    local size = labelWidth(option)

    if used + size > width then
      wrap()
    end

    used += size + SPACE.sm

    table.insert(row, choiceButton(`{key}{i}`, option, isOn(option.value), onPick))
  end

  wrap()
  local height = #rows * (style.CONTROL.md + SPACE.sm) - SPACE.sm

  return ui.column({ key = key, height = height, gap = SPACE.sm, align = "start" }, rows)
end

-- The width of equal cells that share a row, at least `least` wide, in rows as even as they can be.
local function fitting(count: number, width: number, least: number): number
  local fits = math.clamp((width + SPACE.sm) // (least + SPACE.sm), 1, math.max(1, count))
  local columns = math.ceil(count / math.ceil(count / fits))

  return (width - (columns - 1) * SPACE.sm) / columns
end

-- One of `options`, as buttons of one size that fill `width`.
function M.choice(key: string, options: { Option }, selected: string?, onPick: (string) -> (), width: number): UiNode
  local widest = 0

  for _, option in options do
    widest = math.max(widest, labelWidth(option))
  end

  local size = fitting(#options, width, widest)
  local columns = (width + SPACE.sm + 1) // (size + SPACE.sm)
  local rows: { UiNode } = {}

  for first = 1, #options, columns do
    local row: { UiNode } = {}

    for i = first, math.min(first + columns - 1, #options) do
      local option = options[i]
      table.insert(row, choiceButton(`{key}{i}`, option, option.value == selected, onPick, size))
    end

    table.insert(rows, ui.row({ key = `row{first}`, gap = SPACE.sm }, row))
  end

  return ui.column({ key = key, width = width, gap = SPACE.sm, align = "start" }, rows)
end

-- One of `options`, as an icon with its name under it. Names of any length then take the same room.
function M.tiles(key: string, options: { Option }, selected: string, onPick: (string) -> (), width: number): UiNode
  local size = fitting(#options, width, style.text(TILE))
  local columns = (width + SPACE.sm + 1) // (size + SPACE.sm)
  local rows: { UiNode } = {}
  local row: { UiNode } = {}

  for i, option in options do
    local function pick()
      onPick(option.value)
    end

    local isOn = option.value == selected

    table.insert(
      row,
      ui.column({ key = `{key}{i}`, width = size, gap = SPACE.xs, align = "stretch" }, {
        ui.button({
          key = "pick",
          glyph = option.glyph,
          glyphSize = style.GLYPH.lg,
          variant = "outline",
          selected = isOn,
          controlSize = "md",
          contentAlign = "center",
          onClick = pick,
        }),
        ui.label({
          text = option.label,
          fontSize = TYPE.mini,
          fontWeight = if isOn then "semibold" else nil,
          color = if isOn then nil else "on_surface_variant",
          textAlign = "center",
          maxLines = 1,
        }),
      })
    )

    if #row == columns or i == #options then
      table.insert(rows, ui.row({ key = `row{i}`, gap = SPACE.sm }, row))
      row = {}
    end
  end

  return ui.column({ key = key, width = width, gap = SPACE.sm, align = "start" }, rows)
end

-- Parts of one screen, in a strip of their own so they do not look like one more choice.
function M.tabs(key: string, options: { Option }, selected: string, onPick: (string) -> (), width: number): UiNode
  local size = (width - 2 * SPACE.xs - (#options - 1) * SPACE.xs) / #options
  local tabs: { UiNode } = {}

  for i, option in options do
    tabs[i] = ui.button({
      key = `{key}{i}`,
      width = size,
      text = M.besideGlyph(option.label, option.glyph),
      glyph = option.glyph,
      variant = if option.value == selected then "default" else "ghost",
      controlSize = "sm",
      contentAlign = "center",
      onClick = function()
        onPick(option.value)
      end,
    })
  end

  return ui.row({
    key = key,
    width = width,
    gap = SPACE.xs,
    padding = SPACE.xs,
    radius = style.radius(style.RADIUS.lg),
    fill = style.cardFill(),
  }, tabs)
end

-- The width of `count` of `total` equal columns, with the gaps between them.
function M.part(width: number, count: number, total: number): number
  return (width - (total - 1) * SPACE.md) / total * count + (count - 1) * SPACE.md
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

-- A drawing and its form: side by side where the panel is wide, or one above the other.
function M.panes(isWide: boolean, children: { UiNode }): UiNode
  return if isWide
    then ui.row({ key = "wide", flexGrow = 1, gap = SPACE.md, align = "stretch" }, children)
    else ui.column({ key = "narrow", flexGrow = 1, gap = SPACE.md, align = "stretch" }, children)
end

-- A card that scrolls inside. The bar shows in its padding, so the content lines up on both sides.
function M.pane(key: string, width: number, gap: number, children: { UiNode }): UiNode
  return ui.column({
    key = key,
    width = width,
    flexGrow = 1,
    paddingH = SPACE.lg,
    paddingV = SPACE.lg - tokens.SCROLL_INSET.y,
    align = "start",
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
  }, { M.scroll("pane", M.paneRoom(width), gap, children) })
end

function M.paneRoom(width: number): number
  return width - 2 * SPACE.lg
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
    fill = if string.sub(color, 1, 1) == "#" then `{color}24` else `{color}/0.14`,
  }, children)
end

-- A centered invitation: what is missing and what to do.
function M.empty(glyph: string, title: string, detail: string, action: UiNode?, width: number, height: number?): UiNode
  local children = {
    ui.row({
      width = EMPTY_BADGE,
      height = EMPTY_BADGE,
      radius = style.round(EMPTY_BADGE),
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
    height = height,
    gap = SPACE.md,
    paddingV = if height then nil else 2 * SPACE.xl,
    align = "center",
    justify = "center",
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
  }, children)
end

return table.freeze(M)
