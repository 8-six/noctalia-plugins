--!strict
-- The blocks of the panel: marks, the large block, lists, and choices.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("./style.luau")

export type Look = { glyph: string?, letters: string?, color: string }

export type Row = {
  key: string,
  look: Look,
  title: string,
  detail: string?, -- gives it a second line and a larger mark
  value: string?,
  valueColor: string?,
  ending: UiNode?,
  tooltip: string?,
  onClick: (() -> ())?,
}

export type Choice = { key: string, look: Look, name: string?, isOn: boolean, onClick: () -> () }
export type Pill = { value: string, name: string }
export type StageButton = { key: string, glyph: string, words: string, onClick: () -> () }
type Stage = { key: string, width: number, look: Look, title: string, detail: string, onClick: (() -> ())? }

local GAP, STAGE = style.GAP.block, 16
local MARK, LARGE = 32, 44
local GLYPH_SHARE, SMALL_GLYPH = 0.54, 16
local BUTTON, BUTTON_GLYPH = 36, 16
local PILL, TRACK = 28, 3
local ROW, TALL, ROW_PADDING = 32, 46, 6
local VALUE, LETTER, ENDING = 130, 7.5, 24 -- the most a value takes, and about what a letter of it does

local M = { MARK = MARK }

-- A circle with an icon, or with the letters of an account.
function M.mark(look: Look, size: number): UiNode
  local letters = look.letters
  local hasLetters = letters ~= nil and look.glyph == nil

  return ui.column({
    key = "mark",
    width = size,
    height = size,
    radius = style.round(size),
    fill = style.tint(look.color, if hasLetters then 0.2 else 0.14),
    border = if hasLetters then look.color else nil,
    align = "center",
    justify = "center",
  }, {
    if hasLetters
      then label.value(letters or "", {
        key = "letters",
        fontSize = if size < LARGE then style.TYPE.mini else style.TYPE.body,
        fontWeight = "semibold",
        maxWidth = size - 2 * style.GAP.mark,
      })
      else ui.glyph({
        key = "glyph",
        name = look.glyph or "key",
        size = math.round(size * GLYPH_SHARE),
        color = look.color,
      }),
  })
end

function M.words(title: string, detail: string?, width: number): UiNode
  return ui.column({ key = "words", width = width, gap = style.GAP.mark, align = "start" }, {
    label.value(title, { key = "title", fontWeight = "semibold", maxWidth = width }),
    label.quiet(detail or "", { key = "detail", maxWidth = width, visible = detail ~= nil }),
  })
end

local function stageWords(stage: Stage, ink: string?): UiNode
  local width = stage.width - 2 * STAGE - LARGE - style.SPACE.md

  return ui.column({ key = "words", width = width, gap = style.GAP.mark, align = "start" }, {
    label.value(stage.title, {
      key = "title",
      fontSize = style.TYPE.header,
      fontWeight = "bold",
      color = ink,
      maxWidth = width,
    }),
    label.quiet(stage.detail, {
      key = "detail",
      color = if ink then style.tint(ink, 0.8) else nil,
      maxWidth = width,
      maxLines = 2,
    }),
  })
end

-- The large block that says what goes on. Without a color it waits for something.
function M.stage(stage: Stage, color: string?, below: { UiNode }): UiNode
  local ink = if color then style.ink(color) else nil
  local look = if ink then { glyph = stage.look.glyph, letters = stage.look.letters, color = ink } else stage.look
  local mark = M.mark(look, LARGE)

  if ink and mark.children[1].type == "label" then
    mark.children[1].props.color = ink
  end

  local children: { UiNode } = {
    ui.row({ key = "what", gap = style.SPACE.md, align = "center" }, { mark, stageWords(stage, ink) }),
  }
  table.move(below, 1, #below, 2, children)

  return ui.column({
    key = stage.key,
    width = stage.width,
    padding = STAGE,
    gap = STAGE,
    radius = style.radius(style.RADIUS.xl),
    fill = color or style.cardFill(),
    border = if color then nil else style.border(),
    align = "start",
    onClick = stage.onClick,
  }, children)
end

-- The buttons on a large block of this color; the first one is the main one.
function M.stageButtons(width: number, color: string, buttons: { StageButton }): UiNode
  local each = (width - 2 * STAGE - (#buttons - 1) * style.SPACE.sm) / #buttons
  local dark = style.ink(color)
  local nodes: { UiNode } = {}

  for i, button in buttons do
    local isStrong = i == 1
    local ink = if isStrong then color else dark
    local node = ui.row({
      key = button.key,
      width = each,
      height = style.text(BUTTON),
      gap = style.GAP.icon,
      radius = style.round(BUTTON),
      fill = if isStrong then dark else style.tint(dark, 0.14),
      align = "center",
      justify = "center",
      onClick = button.onClick,
    }, {
      ui.glyph({ key = "glyph", name = button.glyph, size = BUTTON_GLYPH, color = ink }),
      label.value(button.words, {
        key = "words",
        fontWeight = "semibold",
        color = ink,
        maxWidth = each - BUTTON_GLYPH - 4 * style.GAP.icon,
      }),
    })
    nodes[i] = lit.on(`stage:{button.key}`, node, { fill = style.tint(dark, if isStrong then 0.85 else 0.24) })
  end

  return ui.row({ key = "buttons", gap = style.SPACE.sm }, nodes)
end

-- One of a few on a common track.
function M.pills(key: string, width: number, pills: { Pill }, picked: string, onPick: (string) -> ()): UiNode
  local height = style.text(PILL)
  local each = (width - 2 * TRACK) / #pills
  local nodes: { UiNode } = {}

  for i, pill in pills do
    local isPicked = pill.value == picked
    local node = ui.row({
      key = pill.value,
      width = each,
      height = height,
      radius = style.round(height),
      fill = if isPicked then "on_surface/0.14" else "on_surface/0",
      align = "center",
      justify = "center",
      onClick = function()
        onPick(pill.value)
      end,
    }, {
      label.value(pill.name, {
        key = "name",
        fontSize = style.TYPE.dense,
        fontWeight = if isPicked then "semibold" else "normal",
        maxWidth = each - 2 * TRACK,
      }),
    })
    nodes[i] = if isPicked then node else lit.on(`{key}:{pill.value}`, node, { fill = "on_surface/0.1" })
  end

  return ui.row(
    { key = key, width = width, padding = TRACK, radius = style.round(height + 2 * TRACK), fill = "on_surface/0.1" },
    nodes
  )
end

local function choice(key: string, one: Choice, width: number, height: number): UiNode
  local color = one.look.color
  local children: { UiNode } = {
    if one.look.glyph
      then ui.glyph({
        key = "glyph",
        name = one.look.glyph,
        size = 20,
        color = if one.isOn then color else "on_surface",
      })
      else M.mark(one.look, MARK),
  }

  if one.name then
    table.insert(
      children,
      label.quiet(one.name, {
        key = "name",
        color = if one.isOn then "on_surface" else nil,
        fontWeight = if one.isOn then "semibold" else nil,
        maxWidth = width - style.GAP.icon,
      })
    )
  end

  return lit.on(
    `{key}:{one.key}`,
    ui.column({
      key = one.key,
      width = width,
      height = style.text(height),
      gap = style.GAP.icon,
      radius = style.radius(style.RADIUS.xl),
      fill = if one.isOn then style.tint(color, 0.16) else style.cardFill(),
      border = if one.isOn then color else style.border(),
      align = "center",
      justify = "center",
      onClick = one.onClick,
    }, children),
    if one.isOn then { fill = style.tint(color, 0.24) } else style.cardLit()
  )
end

-- Small blocks to choose one from, so many in a line.
function M.choices(key: string, width: number, height: number, columns: number, choices: { Choice }): UiNode
  local gap = style.SPACE.sm
  local each = (width - (columns - 1) * gap) / columns
  local lines: { UiNode } = {}

  for first = 1, #choices, columns do
    local line: { UiNode } = {}

    for i = first, math.min(first + columns - 1, #choices) do
      table.insert(line, choice(key, choices[i], each, height))
    end

    table.insert(lines, ui.row({ key = `line{first}`, gap = gap }, line))
  end

  return ui.column({ key = key, gap = gap, align = "start" }, lines)
end

function M.row(id: string, row: Row, width: number): UiNode
  local isTall = row.detail ~= nil
  local size = if isTall then MARK else SMALL_GLYPH
  local valueRoom = style.text(math.min(VALUE, LETTER * ((utf8.len(row.value or "") or 0) + 2)))
  local taken = valueRoom + (if row.ending then ENDING + GAP else 0)
  local room = width - size - 2 * GAP - taken
  local children: { UiNode } = {
    if isTall
      then M.mark(row.look, MARK)
      else ui.glyph({ key = "mark", name = row.look.glyph or "key", size = SMALL_GLYPH, color = row.look.color }),
    if isTall then M.words(row.title, row.detail, room) else label.value(row.title, { key = "name", maxWidth = room }),
    ui.spacer({ key = "room", flexGrow = 1 }),
  }

  if row.value then
    table.insert(children, label.quiet(row.value, { key = "value", color = row.valueColor, maxWidth = valueRoom }))
  end

  table.insert(children, row.ending :: any)

  local node = ui.row({
    key = row.key,
    width = width + 2 * ROW_PADDING,
    height = style.text(if isTall then TALL else ROW),
    paddingH = ROW_PADDING,
    gap = GAP,
    radius = style.softened(style.RADIUS.md),
    align = "center",
    translateX = -ROW_PADDING,
    tooltip = row.tooltip,
    onClick = row.onClick,
  }, children)

  return if row.onClick then lit.on(`{id}:{row.key}`, node) else node
end

function M.list(key: string, rows: { Row }, width: number): UiNode
  local nodes: { UiNode } = {}

  for i, row in rows do
    nodes[i] = M.row(key, row, width)
  end

  return ui.column({ key = key, width = width, align = "start" }, nodes)
end

return table.freeze(M)
