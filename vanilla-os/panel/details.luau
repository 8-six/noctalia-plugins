--!strict
-- What this system runs and what was changed in it. It only shows: `abroot kargs` and `abroot pkg`
-- change it.

local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local line = require("./line.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local SPACE = style.SPACE
local LETTERS = 46 -- of a name and a value on one line
local MAX_LINES = 20

local M = {}

-- A short value stands at the end of the line of its name, and a long one below it, whole.
local function entry(key: string, value: string, width: number): UiNode
  local words = noctalia.tr(`details.{key}`)
  local name = label.quiet(words, { key = "name" })

  if #words + #value <= LETTERS and not style.isTextLarge() then
    return ui.row({ key = key, gap = SPACE.md, align = "center" }, {
      name,
      ui.spacer({ key = "room", flexGrow = 1 }),
      label.value(value, { key = "value" }),
    })
  end

  return ui.column({ key = key, gap = style.GAP.mark, align = "start" }, {
    name,
    label.value(value, { key = "value", maxWidth = width, maxLines = MAX_LINES }),
  })
end

local function names(list: { string }): string
  return if #list > 0 then table.concat(list, ", ") else noctalia.tr("details.none")
end

-- Without ABRoot there is nothing to show or to set.
function M.has(current: snapshot.Snapshot): boolean
  return current.phase ~= "unsupported" and (current.system ~= nil or current.schedule ~= nil)
end

local function facts(system: snapshot.System, version: snapshot.Version?, room: number): UiNode
  local entries = {
    entry("kernel", system.kernel, room),
    entry("arguments", if system.arguments ~= "" then system.arguments else noctalia.tr("details.none"), room),
    entry("added", names(system.added), room),
    entry("removed", names(system.removed), room),
  }

  if #system.pending > 0 then
    table.insert(entries, entry("pending", names(system.pending), room))
  end

  if version then
    table.insert(entries, 1, entry("image", text.digest(version), room))
  end

  return style.card({ key = "entries" }, { line.list(entries) })
end

-- The page, which takes the place of the other cards: what is rarely looked at or changed.
function M.page(
  current: snapshot.Snapshot,
  updates: UiNode?,
  diagnosis: UiNode,
  width: number,
  onBack: () -> ()
): { UiNode }
  local children = {
    header.page(noctalia.tr("details.title"), onBack, {}),
  }

  if updates then
    table.insert(children, updates)
  end

  table.insert(children, diagnosis)

  if current.system then
    table.insert(children, facts(current.system, current.version, style.inside(width)))
  end

  return children
end

return table.freeze(M)
