--!strict
-- Who is connected, as faces with their name and how much video they get.

local label = require("../shared/label.luau")
local room = require("../lib/room.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local COLUMNS, MOST = 5, 10
local LOW = 860 -- a screen that is not higher has room for one line
local FACE, HEIGHT, SPEED_HEIGHT = 44, 68, 16
local COLORS = { "primary", "secondary", "tertiary" }

local M = {}

local function face(person: room.Person, color: string, width: number): UiNode
  local hasSpeed = style.config().showsSpeed

  return ui.column({
    key = person.id,
    width = width,
    height = style.text(if hasSpeed then HEIGHT + SPEED_HEIGHT else HEIGHT),
    gap = style.GAP.mark,
    align = "center",
  }, {
    ui.column({
      key = "face",
      width = FACE,
      height = FACE,
      radius = style.round(FACE),
      fill = `{color}/0.2`,
      border = color,
      align = "center",
      justify = "center",
      tooltip = person.name,
    }, { label.value(room.initials(person.name), { fontWeight = "semibold" }) }),
    label.quiet(person.name, { key = "name", color = "on_surface", maxWidth = width - style.GAP.icon }),
    label.quiet(text.speed(person.speed), {
      key = "speed",
      fontSize = style.TYPE.mini,
      maxWidth = width,
      visible = hasSpeed,
    }),
  })
end

local function faces(people: { room.Person }, width: number, most: number): UiNode
  local each = width / COLUMNS
  local count = math.min(#people, most)
  local lines: { UiNode } = {}

  for first = 1, count, COLUMNS do
    local line: { UiNode } = {}

    for i = first, math.min(first + COLUMNS - 1, count) do
      table.insert(line, face(people[i], COLORS[(i - 1) % #COLORS + 1], each))
    end

    table.insert(lines, ui.row({ key = `line{first}` }, line))
  end

  return ui.column({ key = "faces", gap = style.GAP.icon, align = "start" }, lines)
end

function M.draw(people: { room.Person }, width: number, height: number): UiNode
  local inside = style.inside(width)
  local most = if height <= LOW then COLUMNS else MOST

  if #people == 0 then
    return style.card("people", {
      label.value(noctalia.tr("people.none"), { key = "title", fontWeight = "semibold", maxWidth = inside }),
      label.quiet(noctalia.tr("people.none_detail"), { key = "detail", maxWidth = inside, maxLines = 2 }),
    }, style.GAP.mark)
  end

  local children = {
    ui.row({ key = "title", gap = style.GAP.icon, align = "center" }, {
      label.value(noctalia.tr("people.title"), { key = "words", fontWeight = "semibold" }),
      label.quiet(tostring(#people), { key = "count" }),
    }),
    faces(people, inside, most),
  }

  if #people > most then
    table.insert(children, label.quiet(noctalia.trp("people.more", #people - most), { key = "more" }))
  end

  return style.card("people", children)
end

return table.freeze(M)
