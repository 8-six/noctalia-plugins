--!strict
-- A folder to choose a file from. A click on a file sends it.

local files = require("../lib/files.luau")
local label = require("../shared/label.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local ABOVE = 3 -- the folder and the field, in rows
local MOST = 60 -- the search finds the others
local GLYPH = 16

local M = {}

local function row(view: views.View, file: files.File, width: number): UiNode
  return rows.draw({
    id = `file:{file.name}`,
    mark = ui.glyph({
      key = "mark",
      name = if file.isFolder then "folder" else "file",
      size = GLYPH,
      color = if file.isFolder then "primary" else "on_surface_variant",
    }),
    name = file.name,
    value = if file.isFolder then "" else text.size(file.size),
    onClick = function()
      if file.isFolder then
        view.handlers.browse(file.path)
      else
        view.handlers.sendFile(file.path)
      end
    end,
  }, width)
end

local function list(view: views.View, found: { files.File }, width: number, maxRows: number): UiNode
  local count = math.min(#found, MOST)
  local room = rows.room(width, count, maxRows)
  local children: { UiNode } = {}

  for i = 1, count do
    children[i] = row(view, found[i], room)
  end

  return rows.list(children, width, count, maxRows)
end

function M.draw(view: views.View, width: number, maxRows: number): UiNode
  local found = view.files
  local empty = if found == nil then "send.unreadable" else "send.empty"

  return ui.column({ key = "files", gap = style.GAP.icon, align = "stretch" }, {
    ui.row({ key = "folder", gap = style.GAP.icon, align = "center" }, {
      ui.button({
        key = "up",
        glyph = "arrow-up",
        variant = "ghost",
        controlSize = "sm",
        tooltip = noctalia.tr("send.up"),
        enabled = view.folder ~= "/",
        onClick = function()
          view.handlers.browse(files.parent(view.folder))
        end,
      }),
      label.value(files.name(view.folder), {
        key = "name",
        fontWeight = "semibold",
        maxWidth = width - style.CONTROL.sm - style.GAP.icon,
      }),
    }),
    ui.input({
      key = "words",
      value = view.query,
      placeholder = noctalia.tr("send.search"),
      controlSize = "sm",
      onChange = view.handlers.search,
    }),
    if found and #found > 0
      then list(view, found, width, maxRows - ABOVE)
      else label.quiet(noctalia.tr(empty), { key = "none", maxWidth = width }),
  })
end

return table.freeze(M)
