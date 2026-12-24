--!strict
-- Form parts and small controls. Fields keep their label, hint and error in the same place, so a
-- message never moves what is below it more than one line.

local style = require("./style.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local CHIP_HEIGHT, EDITOR_PADDING = 32, 4
export type Option = { value: string, label: string, glyph: string? }
type Variant = "default" | "primary" | "secondary" | "destructive" | "outline" | "ghost"

local M = {}

function M.caption(content: string, color: string?, width: number?): UiNode
  return ui.label({
    text = content,
    fontSize = TYPE.caption,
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
      ui.label({ key = "title", text = title, fontSize = TYPE.body, fontWeight = "semibold", color = "on_surface" })
    )
  end

  table.move(children, 1, #children, #content + 1, content)

  return ui.column({
    key = title,
    width = width,
    gap = SPACE.md,
    padding = SPACE.lg,
    radius = style.radius(style.CORNER.lg, style.cornerScale()),
    fill = "surface_container",
    align = "stretch",
  }, content)
end

-- `problem` replaces the hint while it is there.
function M.field(label: string, control: UiNode, hint: string?, problem: string?, width: number?): UiNode
  local children = {
    ui.label({
      key = "label",
      text = label,
      fontSize = TYPE.label,
      fontWeight = "medium",
      color = if problem then "error" else "on_surface_variant",
    }),
    control,
  }

  if problem or hint then
    table.insert(
      children,
      ui.row(
        { key = "hint", gap = 4, align = "center" },
        if problem
          then {
            ui.glyph({ name = "alert-circle", size = 12, color = "error" }),
            M.caption(problem, "error", if width then width - 20 else nil),
          }
          else { M.caption(hint or "", nil, width) }
      )
    )
  end

  return ui.column({ key = `field:{label}`, width = width, gap = 6, align = "stretch" }, children)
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

-- A box for code. The host rounds a tall input as much as a short one, so the frame is ours.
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
    radius = style.radius(style.CORNER.sm, style.cornerScale()),
    fill = "surface_container_high",
    border = if hasProblem then "error" else "outline_variant",
    borderWidth = 1,
  }, { input })
end

function M.segmented(key: string, options: { Option }, selected: string?, onPick: (string) -> ()): UiNode
  local shown = table.create(#options) :: { UiSegmentedOption }
  local selectedIndex: number? = nil

  for i, option in options do
    shown[i] = { label = option.label, value = option.value, glyph = option.glyph }

    if option.value == selected then
      selectedIndex = i - 1
    end
  end

  return ui.segmented({
    key = key,
    options = shown,
    selectedIndex = selectedIndex,
    onChange = function(_index, value)
      onPick(value)
    end,
  })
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
    ui.label({ text = label, fontSize = TYPE.body, color = "on_surface", flexGrow = 1 }),
  })
end

-- Pickable values that wrap by their estimated width.
function M.chips(
  key: string,
  options: { Option },
  isOn: (string) -> boolean,
  onPick: (string) -> (),
  width: number
): UiNode
  local rows: { UiNode } = {}
  local row: { UiNode } = {}
  local used = 0

  for i, option in options do
    local selected = isOn(option.value)
    local size = (utf8.len(option.label) or #option.label) * 7.5 + 30 + (if selected then 20 else 0)

    if used + size > width and #row > 0 then
      table.insert(rows, ui.row({ height = CHIP_HEIGHT, gap = SPACE.sm, align = "center" }, row))
      row, used = {}, 0
    end

    used += size + SPACE.sm

    table.insert(
      row,
      ui.button({
        -- A glyph cannot be taken away from a button, so a chosen chip is another button.
        key = `{key}{i}{selected}`,
        text = option.label,
        glyph = if selected then "check" else nil,
        controlSize = "sm",
        variant = if selected then "secondary" else "outline",
        onClick = function()
          onPick(option.value)
        end,
      })
    )
  end

  if #row > 0 then
    table.insert(rows, ui.row({ height = CHIP_HEIGHT, gap = SPACE.sm, align = "center" }, row))
  end

  local height = #rows * (CHIP_HEIGHT + SPACE.sm) - SPACE.sm

  return ui.column({ key = key, height = height, gap = SPACE.sm }, rows)
end

-- A scrolling column of fixed width: ui.scroll alone takes the width it finds.
function M.scroll(key: string, width: number, children: { UiNode }): UiNode
  return ui.column({ key = key, width = width, align = "stretch" }, {
    ui.scroll({ key = "scroll", flexGrow = 1, gap = SPACE.md }, children),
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
    text = label,
    glyph = glyph,
    variant = variant,
    enabled = isEnabled ~= false,
    onClick = onClick,
  })
end

function M.iconButton(key: string, glyph: string, tooltip: string, onClick: () -> ()): UiNode
  return ui.button({ key = key, glyph = glyph, variant = "ghost", tooltip = tooltip, onClick = onClick })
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
    ui.glyph({ name = glyph, size = 16, color = color }),
    ui.label({ text = content, fontSize = TYPE.label, color = "on_surface", flexGrow = 1, maxLines = 3 }),
  }

  for _, action in actions or {} do
    table.insert(children, action)
  end

  return ui.row({
    key = key,
    width = width,
    minHeight = 44,
    gap = SPACE.sm,
    align = "center",
    paddingH = SPACE.md,
    paddingV = SPACE.xs,
    radius = style.radius(style.CORNER.md, style.cornerScale()),
    fill = if string.sub(color, 1, 1) == "#" then color .. "24" else `{color}/0.14`,
  }, children)
end

-- A centered invitation: what is missing and what to do.
function M.empty(glyph: string, title: string, detail: string, action: UiNode?, width: number): UiNode
  local children = {
    ui.row(
      { width = 64, height = 64, radius = style.FULL, fill = "primary/0.14", align = "center", justify = "center" },
      {
        ui.glyph({ name = glyph, size = 30, color = "primary" }),
      }
    ),
    ui.label({ text = title, fontSize = TYPE.title, fontWeight = "bold", color = "on_surface" }),
    ui.label({
      text = detail,
      fontSize = TYPE.body,
      color = "on_surface_variant",
      textAlign = "center",
      maxWidth = width - 120,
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
    paddingV = 48,
    align = "center",
    radius = style.radius(style.CORNER.xl, style.cornerScale()),
    fill = "surface_container",
  }, children)
end

return table.freeze(M)
