--!strict
-- The page with the packages that an update of the system changes.

local changes = require("../lib/changes.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")

local MAX_SHOWN = 200 -- of a kind; a render has a limit in time
local LETTERS = 44 -- of a name and its versions on one line
local AROUND = 60 -- the header

local M = {}

local function versions(change: changes.Change): string
  if change.before == "" or change.after == "" then
    return change.before .. change.after
  end

  return `{change.before} → {change.after}`
end

function M.summary(list: { changes.Change }): string
  local parts: { string } = {}

  for _, kind in changes.KINDS do
    local count = #changes.ofKind(list, kind)

    if count > 0 then
      table.insert(parts, noctalia.trp(`changes.{kind}`, count))
    end
  end

  return table.concat(parts, " · ")
end

-- The versions stand at the end of the line, or below when both are too long for one.
local function entry(key: string, change: changes.Change, width: number): UiNode
  local words = versions(change)
  local quiet = label.quiet(words, { key = "versions", maxWidth = width, maxLines = 2 })

  if utf8.len(change.name .. words) :: number > LETTERS or style.isTextLarge() then
    return ui.column({ key = key, width = width, align = "start" }, {
      label.value(change.name, { key = "name", maxWidth = width }),
      quiet,
    })
  end

  return ui.row({ key = key, width = width, align = "center" }, {
    label.value(change.name, { key = "name" }),
    ui.spacer({ key = "room", flexGrow = 1 }),
    quiet,
  })
end

local function group(list: { changes.Change }, kind: changes.Kind, width: number): UiNode?
  local found = changes.ofKind(list, kind)

  if #found == 0 then
    return nil
  end

  local children = { label.value(noctalia.trp(`changes.{kind}`, #found), { key = "title", fontWeight = "semibold" }) }

  for i = 1, math.min(MAX_SHOWN, #found) do
    local change = found[i]
    table.insert(children, entry(`package{i}`, change, width))
  end

  if #found > MAX_SHOWN then
    table.insert(children, label.quiet(noctalia.tr("changes.more", { count = #found - MAX_SHOWN }), { key = "more" }))
  end

  return ui.column({ key = kind, gap = style.GAP.icon, align = "start" }, children)
end

-- `room` is the height that the screen has for the panel.
function M.page(list: { changes.Change }, width: number, room: number, onBack: () -> ()): { UiNode }
  local inset = tokens.SCROLL_INSET.x
  local inside = width - tokens.SCROLL_GUTTER - 2 * style.SPACE.xs
  local groups: { UiNode } = {}

  for _, kind in changes.KINDS do
    table.insert(groups, group(list, kind, inside) :: any)
  end

  return {
    header.page(noctalia.tr("changes.title"), onBack, {}),
    ui.column({
      key = "view",
      width = width + inset,
      height = math.min(style.text(560), room - AROUND),
      paddingH = style.SPACE.xs,
      align = "stretch",
      translateX = -inset,
    }, { ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.card }, groups) }),
  }
end

return table.freeze(M)
