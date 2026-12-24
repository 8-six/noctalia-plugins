--!strict
-- The unsaved card, drawn beside its form.

local body = require("../ui/body.luau")
local context = require("./context.luau")
local interaction = require("../lib/interaction.luau")
local looks = require("../lib/look.luau")
local style = require("../ui/style.luau")

type Panel = context.Panel

local HEADER = style.CONTROL.lg

local M = {}

export type Props = {
  title: string,
  width: number,
  height: number, -- of the body
  look: looks.Look,
  onZoom: ((from: number, to: number) -> ())?, -- a range in ms
}

local function chartEvents(self: Panel, props: Props): interaction.Events
  local state = if self.preview then self.preview.state else nil
  local model = if state then state.model else nil
  local onZoom = props.onZoom

  return interaction.events(context.cardUi(self, "preview").chart, {
    onChange = function()
      context.invalidate(self)
    end,
    canPick = true,
    onZoom = if onZoom
        and model
        and model.kind == "timeseries"
      then function(from, to)
        onZoom(interaction.momentAt(model, from), interaction.momentAt(model, to))
      end
      else nil,
  })
end

function M.draw(self: Panel, props: Props): UiNode
  local preview, width, padding = self.preview, props.width, props.look.padding
  local cardUi = context.cardUi(self, "preview")
  local headerRow = {
    ui.label({
      key = "title",
      text = props.title,
      fontSize = style.TYPE.body,
      fontWeight = "semibold",
      color = "on_surface",
      flexGrow = 1,
      maxLines = 1,
    }),
  }

  if preview and preview.isLoading then
    table.insert(
      headerRow,
      ui.glyph({ key = "busy", name = "loader-2", size = style.GLYPH.sm, color = "on_surface_variant" })
    )
  end

  local hasOutline = props.look.hasOutline and style.hasCardBorders()

  return ui.column({
    key = "preview",
    width = width,
    height = HEADER + props.height + padding,
    align = "start",
    radius = style.radius(props.look.corner),
    fill = "surface_container",
    border = if hasOutline then self.outline.color else "outline_variant/0.18",
    borderWidth = if hasOutline then self.outline.width else style.BORDER,
  }, {
    ui.row({ width = width, height = HEADER, paddingH = padding, gap = style.SPACE.sm, align = "center" }, headerRow),
    body.draw({
      state = if preview then preview.state else nil,
      width = width,
      height = props.height,
      padding = padding,
      look = props.look,
      chart = cardUi.chart,
      events = chartEvents(self, props),
      tween = context.tween(self, "preview", 0),
      actions = {},
    }),
  })
end

return table.freeze(M)
