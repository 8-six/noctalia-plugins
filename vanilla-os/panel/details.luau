--!strict
-- What this system runs and what was changed in it. It only shows: `abroot kargs` and `abroot pkg`
-- change it.

local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local MAX_LINES = 20

local M = {}

local function entry(key: string, value: string, width: number): UiNode
  return ui.column({ key = key, align = "start" }, {
    ui.label({
      key = "label",
      text = noctalia.tr(`details.{key}`),
      fontSize = TYPE.mini,
      color = "on_surface_variant",
      maxLines = 1,
    }),
    ui.label({ key = "value", text = value, fontSize = TYPE.caption, maxWidth = width, maxLines = MAX_LINES }),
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

  return style.card("entries", entries)
end

-- The page, which takes the place of the other cards: what is rarely looked at or changed.
function M.page(current: snapshot.Snapshot, updates: UiNode?, width: number, onBack: () -> ()): { UiNode }
  local children = {
    ui.row({ key = "head", gap = SPACE.sm, align = "center" }, {
      ui.button({
        key = "back",
        glyph = "arrow-left",
        variant = "ghost",
        controlSize = "sm",
        tooltip = noctalia.tr("details.back"),
        onClick = onBack,
      }),
      ui.label({ text = noctalia.tr("details.title"), fontSize = TYPE.title, fontWeight = "bold", maxLines = 1 }),
    }),
  }

  if updates then
    table.insert(children, updates)
  end

  if current.system then
    table.insert(children, facts(current.system, current.version, width - 2 * SPACE.lg))
  end

  return children
end

return table.freeze(M)
