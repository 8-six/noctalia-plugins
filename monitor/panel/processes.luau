--!strict
-- The card with the list, or with the details of one of its rows, under the filter and the buttons.

local client = require("../lib/client.luau")
local details = require("./details.luau")
local keyboard = require("./keyboard.luau")
local layout = require("./layout.luau")
local list = require("./list.luau")
local selections = require("./selection.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local SPACE, CONTROL = style.SPACE, style.CONTROL
local FILTER_WIDTH, FILTER_LEAST = 260, 90
local OTHERS = 330 -- room for the tabs and the buttons beside the filter
local INFO_GLYPH = 16
local TAB_HEIGHT = 28

local M = {}

local function button(self: selections.Selection, key: "ask" | "force", signal: client.Signal): UiNode
  local row = selections.current(self)
  local isConfirming = row ~= nil and self.confirming == `{row.id}:{signal}`

  return ui.button({
    key = key,
    text = noctalia.tr(if isConfirming then "finish.confirm" else `finish.{key}`),
    tooltip = noctalia.tr(if isConfirming then "finish.again" else `finish.{key}_hint`),
    variant = if key == "force" then "ghost" elseif row then "destructive" else "default",
    controlSize = "sm",
    fontSize = style.TYPE.caption,
    enabled = row ~= nil,
    onClick = function()
      local current = selections.current(self)

      if current then
        selections.finish(self, current, signal)
      end
    end,
  })
end

-- The frame of the host turns bright with the keyboard in it, as it is from the start. The caret says enough.
local function filter(self: selections.Selection, width: number): UiNode
  return ui.row({
    key = "filter",
    width = math.clamp(width - style.text(OTHERS), FILTER_LEAST, FILTER_WIDTH),
    height = CONTROL.sm,
    radius = style.radius(style.RADIUS.md),
    border = "outline_variant",
  }, {
    ui.input({
      key = `opening{self.opening}`, -- an input owns its text, so a new one starts over
      flexGrow = 1,
      controlSize = "sm",
      frameVisible = false,
      fontSize = style.TYPE.caption,
      placeholder = noctalia.tr("filter"),
      value = self.query,
      focus = self.isFiltering,
      onChange = function(query)
        selections.search(self, query)
      end,
      onSubmit = function()
        keyboard.enter(self)
      end,
    }),
  })
end

local function tab(self: selections.Selection, key: "apps" | "processes"): UiNode
  local isApps = key == "apps"
  local isChosen = selections.isByApp(self) == isApps

  return ui.row({
    key = key,
    height = style.text(TAB_HEIGHT),
    paddingH = SPACE.md,
    align = "center",
    radius = style.radius(style.RADIUS.md),
    fill = if isChosen then "on_surface/0.09" else "surface/0",
    onClick = function()
      selections.showApps(self, isApps)
    end,
  }, {
    text.value(noctalia.tr(key), {
      fontWeight = if isChosen then "semibold" else "normal",
      color = if isChosen then "on_surface" else "on_surface_variant",
    }),
  })
end

local function toolbar(self: selections.Selection, width: number): UiNode
  local row = selections.current(self)

  return ui.row({ key = "toolbar", width = width, gap = SPACE.sm, height = CONTROL.md, align = "center" }, {
    filter(self, width),
    ui.spacer({ flexGrow = 1 }),
    ui.row({ key = "tabs", gap = style.GAP.mark }, { tab(self, "apps"), tab(self, "processes") }),
    ui.button({
      key = "info",
      glyph = "info-circle",
      glyphSize = INFO_GLYPH,
      variant = "ghost",
      controlSize = "sm",
      tooltip = noctalia.tr("list.details"),
      enabled = row ~= nil,
      onClick = function()
        selections.details(self, self.picked)
      end,
    }),
    button(self, "ask", "TERM"),
  })
end

function M.draw(self: selections.Selection, view: views.View, width: number, height: number): UiNode
  local isChanged = selections.refresh(self, view)
  local inner, room = layout.inside(width), layout.inside(height) - CONTROL.md - SPACE.sm
  local row = if self.detailed then selections.current(self) else nil

  local content = if row
    then {
      details.toolbar(self, row, view.icons, inner, { button(self, "force", "KILL"), button(self, "ask", "TERM") }),
      details.draw(self, row, inner, room),
    }
    else { toolbar(self, inner), list.draw(self, view, inner, room, isChanged) }

  return style.card({ key = "processes", width = width, height = height, gap = SPACE.sm }, content)
end

return table.freeze(M)
