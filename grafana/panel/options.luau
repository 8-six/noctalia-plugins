--!strict
-- What is set once in a while: columns, the size of the panel, connections and the plugin's settings.

local alerts = require("./alerts.luau")
local context = require("./context.luau")
local grid = require("./grid.luau")
local keys = require("../lib/keys.luau")
local kit = require("../ui/kit.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")

type Panel = context.Panel

type Line = {
  key: string,
  glyph: string,
  title: string,
  detail: string,
  trailing: UiNode,
  trailingWidth: number,
  onClick: (() -> ())?,
}

local SPACE, TYPE = style.SPACE, style.TYPE
local MAX_COLUMNS = 4
local COLUMNS_WIDTH, TOGGLE_WIDTH, CHEVRON = 200, 48, 16

local M = {}

local function lineOf(line: Line, width: number): UiNode
  local room = width - kit.BADGE - line.trailingWidth - 2 * SPACE.md

  local node = ui.row({
    key = line.key,
    minHeight = kit.BADGE,
    radius = style.radius(style.RADIUS.md),
    gap = SPACE.md,
    align = "center",
    onClick = line.onClick,
  }, {
    kit.badge(line.glyph, "surface_container_highest", "on_surface_variant"),
    ui.column({ key = "words", flexGrow = 1, align = "start" }, {
      ui.label({
        text = line.title,
        fontSize = TYPE.body,
        fontWeight = "medium",
        maxWidth = room,
        maxLines = 1,
      }),
      ui.label({
        text = line.detail,
        fontSize = TYPE.mini,
        color = "on_surface_variant",
        maxWidth = room,
        maxLines = 1,
      }),
    }),
    line.trailing,
  })

  return if line.onClick then lit.on(line.key, node) else node
end

local function link(key: string, glyph: string, title: string, detail: string, width: number, onClick: () -> ()): UiNode
  return lineOf({
    key = key,
    glyph = glyph,
    title = title,
    detail = detail,
    trailing = ui.glyph({ name = "chevron-right", size = CHEVRON, color = "on_surface_variant" }),
    trailingWidth = CHEVRON,
    onClick = onClick,
  }, width)
end

local function columnsLine(self: Panel, width: number): UiNode
  local counts = table.create(MAX_COLUMNS) :: { kit.Option }

  for count = 1, MAX_COLUMNS do
    counts[count] = { value = tostring(count), label = tostring(count) }
  end

  return lineOf({
    key = "columns",
    glyph = "layout-columns",
    title = noctalia.tr("options.columns"),
    detail = noctalia.tr("options.columns_detail"),
    trailing = kit.tabs("count", counts, tostring(grid.columns(self)), function(value)
      context.send(self, "layout.columns", { columns = tonumber(value), isWide = self.isExpanded })
    end, COLUMNS_WIDTH),
    trailingWidth = COLUMNS_WIDTH,
  }, width)
end

local function sizeLine(self: Panel, width: number): UiNode
  return lineOf({
    key = "size",
    glyph = if self.isExpanded then "arrows-minimize" else "arrows-maximize",
    title = noctalia.tr("options.large"),
    detail = noctalia.tr("options.large_detail"),
    trailing = ui.toggle({
      key = "toggle",
      checked = self.isExpanded,
      onChange = function(_: string)
        noctalia.togglePanel(if self.isExpanded then keys.PANEL_ID else keys.EXPANDED_ID)
      end,
    }),
    trailingWidth = TOGGLE_WIDTH,
  }, width)
end

local function connectionNames(self: Panel): string
  local names: { string } = {}

  for _, connection in if self.config then self.config.connections else {} do
    table.insert(names, connection.name)
  end

  return if #names > 0 then table.concat(names, ", ") else noctalia.tr("conn.none")
end

function M.draw(self: Panel): UiNode
  local width = self.width - 2 * SPACE.lg

  return ui.column({
    key = "options",
    width = self.width,
    gap = SPACE.md,
    padding = SPACE.lg,
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
    border = if style.hasCardBorders() then "outline_variant" else nil,
    align = "stretch",
  }, {
    columnsLine(self, width),
    sizeLine(self, width),
    link("alerts", "bell", noctalia.tr("alerts.title"), alerts.status(self), width, function()
      alerts.open(self)
    end),
    link("connections", "plug-connected", noctalia.tr("conn.title"), connectionNames(self), width, function()
      context.go(self, "connections")
    end),
    link(
      "appearance",
      "palette",
      noctalia.tr("options.appearance"),
      noctalia.tr("options.appearance_detail"),
      width,
      function()
        noctalia.openSettings()
      end
    ),
  })
end

return table.freeze(M)
