--!strict
-- The menu of a right click. The host opens one only while it calls the `onRightClick` of a button, and tells the choice
-- to `onMenu` in the entry.

local rows = require("../lib/rows.luau")
local selections = require("./selection.luau")

type Row = rows.Row

local HANDLER = "onMenu"

local M = {}

local function item(id: string, label: string): PanelContextMenuItem
  local action: PanelContextMenuAction = { kind = "item", id = id, label = label }

  return action
end

local function header(label: string): PanelContextMenuItem
  local words: PanelContextMenuHeader = { kind = "header", label = label }

  return words
end

local function separator(): PanelContextMenuItem
  local line: PanelContextMenuSeparator = { kind = "separator" }

  return line
end

function M.row(self: selections.Selection, row: Row)
  selections.pick(self, row.id)
  -- What ends an app ends all of these.
  local title = if row.pid then row.name else `{row.name}: {noctalia.trp("process_count", #row.processes)}`

  local items: { PanelContextMenuItem } = {
    header(title),
    item("details", noctalia.tr("list.details")),
  }

  if selections.canExpand(self, row) then
    local key = if self.open[row.id] then "list.collapse" else "list.expand"
    table.insert(items, item("expand", noctalia.tr(key)))
  end

  if row.pid then
    table.insert(items, item("copy_pid", noctalia.tr("list.copy_pid")))
    table.insert(items, item("copy_command", noctalia.tr("list.copy_command")))
  end

  table.insert(items, separator())
  table.insert(items, item("finish", noctalia.tr("finish.ask")))
  table.insert(items, item("force", noctalia.tr("finish.force")))
  panel.openContextMenu({ items = items, onActivate = HANDLER, context = row.id })
end

local function chooseRow(self: selections.Selection, action: string, row: Row)
  if action == "details" then
    selections.details(self, row.id)
  elseif action == "expand" then
    selections.expand(self, row.id, not self.open[row.id])
  elseif action == "copy_pid" then
    noctalia.copyToClipboard(tostring(row.pid), "text/plain")
  elseif action == "copy_command" then
    noctalia.copyToClipboard(row.command or "", "text/plain")
  elseif action == "finish" then
    selections.finish(self, row, "TERM")
  elseif action == "force" then
    selections.finish(self, row, "KILL")
  end
end

-- What was chosen, as the host tells it. The row may have ended while the menu was open.
function M.choose(self: selections.Selection, action: string, id: string)
  local row = selections.rowOf(self, id)

  if row then
    chooseRow(self, action, row)
  end
end

return table.freeze(M)
