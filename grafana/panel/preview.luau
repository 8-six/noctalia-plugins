--!strict
-- The unsaved card, drawn beside its form.

local body = require("../ui/body.luau")
local context = require("./context.luau")
local interaction = require("../lib/interaction.luau")
local looks = require("../lib/look.luau")
local motion = require("../shared/motion.luau")
local style = require("../ui/style.luau")

type Panel = context.Panel

export type Props = {
  title: string,
  width: number,
  height: number, -- of the body
  look: looks.Look,
  actions: { body.Action }?, -- after an error
  onZoom: ((from: number, to: number) -> ())?, -- a range in ms
}

local HEADER = style.CONTROL.lg

local M = { MAX_BODY = 300, STAGE_BODY = 200, STAGE_PADDING = style.SPACE.lg }

function M.heightOf(look: looks.Look, bodyHeight: number): number
  return HEADER + bodyHeight + look.padding
end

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
    height = M.heightOf(props.look, props.height),
    align = "start",
    radius = style.radius(props.look.corner),
    fill = style.cardFill(),
    border = if hasOutline then self.outline.color else "outline_variant/0.18",
    borderWidth = if hasOutline then self.outline.width else style.LINE,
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
      actions = props.actions or {},
    }),
  })
end

-- The preview at the size the card has on the panel. Beside a form it stands on a floor of its own, as
-- high as the form; above one its height never changes, so the controls stay where they are.
function M.stage(self: Panel, props: Props, width: number, isBeside: boolean): UiNode
  local shown = table.clone(props)
  local room = if isBeside then width - 2 * M.STAGE_PADDING else width
  local most = if isBeside then M.MAX_BODY else M.STAGE_BODY
  shown.width = motion.value(self.animator, "stage:width", math.min(props.width, room), motion.SPATIAL)
  shown.height = motion.value(self.animator, "stage:height", math.min(props.height, most), motion.SPATIAL)

  return ui.row({
    key = "stage",
    width = width,
    height = if isBeside then nil else M.heightOf(props.look, M.STAGE_BODY),
    align = "center",
    justify = "center",
    radius = style.radius(style.RADIUS.xl),
    border = if isBeside then "outline_variant" else nil,
  }, { M.draw(self, shown) })
end

return table.freeze(M)
