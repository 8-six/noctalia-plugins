--!strict
-- Two captured requests beside each other: what one client does that the other does not.

local comparison = require("../lib/comparison.luau")
local detail = require("./detail.luau")
local flows = require("../lib/flows.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local rows = require("./table.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local ROW, PADDING, RADIUS, NAME, STATUS = 24, 6, 6, 120, 30
local TABLE_SHARE = 0.56 -- of the height, for what is compared above the two bodies
local DIFFERENT = "error/0.1"

local M = {}

-- What the addon wrote about both. nil when the file is of something else.
function M.read(value: any): { views.Detail }?
  if type(value) ~= "table" then
    return nil
  end

  local left, right = detail.read(value[1]), detail.read(value[2])

  return if left and right then { left, right } else nil
end

-- The side that the next click fills. nil when both are there.
local function wanted(state: views.State): views.Hand?
  return state.picking or (if state.left == nil then "left" elseif state.right == nil then "right" else nil)
end

local function numberOf(state: views.State, hand: views.Hand): string?
  return if hand == "left" then state.left else state.right
end

function M.pick(view: views.View, number: string)
  local hand = wanted(view.state) or "right"

  view.update(function(state: any)
    state[hand], state.picking = number, nil
  end)

  if view.state.left and view.state.right then
    view.send("compare", `{view.state.left} {view.state.right}`)
  end
end

local function flowOf(view: views.View, number: string?): flows.Flow?
  for _, flow in view.flows do
    if flow.number == number then
      return flow
    end
  end

  return nil
end

local function side(view: views.View, hand: views.Hand, width: number): UiNode
  local flow = flowOf(view, numberOf(view.state, hand))
  local isPicking = wanted(view.state) == hand
  local words = noctalia.tr(`compare.{hand}`)

  if flow then
    words = `{flow.method} {flow.path}`
  end

  return ui.row({ key = hand, width = width, gap = style.GAP.icon, align = "center", justify = "start" }, {
    label.value(if flow then tostring(flow.status or "–") else "", {
      key = "status",
      fontFamily = style.FONT,
      fontWeight = "semibold",
      color = if flow then style.statusColor(flow.status, flows.hasFailed(flow)) else nil,
    }),
    label.value(words, {
      key = "words",
      fontFamily = if flow then style.FONT else nil,
      fontSize = style.TYPE.dense,
      color = if flow then nil else "on_surface_variant",
      maxWidth = width - style.text(STATUS) - style.CONTROL.sm - 2 * style.GAP.icon,
    }),
    ui.button({
      key = "choose",
      glyph = "pencil",
      variant = "outline",
      selected = isPicking,
      controlSize = "sm",
      tooltip = noctalia.tr("compare.choose"),
      onClick = function()
        view.update(function(state)
          state.picking = if state.picking == hand then nil else hand
        end)
      end,
    }),
  })
end

local function heading(view: views.View, width: number): UiNode
  local half = (width - style.text(NAME) - 2 * style.GAP.block) / 2
  local state = view.state

  return ui.row({ key = "sides", paddingH = PADDING, gap = style.GAP.block, align = "center" }, {
    ui.row({ key = "swap", width = style.text(NAME) - 2 * PADDING, align = "center" }, {
      kit.button({
        key = "swap",
        glyph = "arrows-left-right",
        tooltip = noctalia.tr("compare.swap"),
        isEnabled = state.left ~= nil and state.right ~= nil,
        onClick = function()
          view.update(function()
            state.left, state.right = state.right, state.left
          end)
          view.send("compare", `{state.left} {state.right}`)
        end,
      }),
    }),
    side(view, "left", half),
    side(view, "right", half),
  })
end

local function nameOf(row: comparison.Row): string
  return if row.isHeader then row.key else noctalia.tr(`compare.row.{row.key}`)
end

local function shownValue(row: comparison.Row, value: string): string
  return if row.key == "size" and not row.isHeader then text.size(tonumber(value)) else value
end

local function line(row: comparison.Row, width: number): UiNode
  local name = style.text(NAME) - 2 * PADDING
  local half = (width - style.text(NAME) - 2 * style.GAP.block) / 2

  local function value(key: string, content: string): UiNode
    return label.cell(
      half,
      "start",
      label.value(shownValue(row, content), {
        key = key,
        fontFamily = style.FONT,
        fontSize = style.TYPE.mini,
        color = if row.isSame then "on_surface_variant" else nil,
      })
    )
  end

  return ui.row({
    key = `{if row.isHeader then "header" else "row"}{row.key}`,
    height = style.text(ROW),
    paddingH = PADDING,
    gap = style.GAP.block,
    radius = style.softened(RADIUS),
    fill = if row.isSame then nil else DIFFERENT,
    align = "center",
  }, {
    label.cell(name, "start", label.quiet(nameOf(row))),
    value("left", row.left),
    value("right", row.right),
  })
end

local function countSame(list: { comparison.Row }): number
  local count = 0

  for _, row in list do
    count += if row.isSame then 1 else 0
  end

  return count
end

local function differences(view: views.View, sides: { views.Detail }, width: number, height: number): UiNode
  local list = comparison.rows(sides[1].side, sides[2].side)
  local same = countSame(list)
  local children: { UiNode } = {}

  for _, row in list do
    if view.state.showsSame or not row.isSame then
      table.insert(children, line(row, kit.scrolled(width)))
    end
  end

  if same > 0 then
    table.insert(
      children,
      ui.row({ key = "same", justify = "center" }, {
        ui.button({
          key = "button",
          text = if view.state.showsSame then noctalia.tr("compare.hide") else noctalia.trp("compare.show", same),
          variant = "ghost",
          controlSize = "sm",
          fontSize = style.TYPE.dense,
          onClick = function()
            view.update(function(state)
              state.showsSame = not state.showsSame
            end)
          end,
        }),
      })
    )
  end

  -- The scroll is higher than what it shows, by its margin.
  return ui.column({ key = "differences", width = width, height = height, align = "start" }, {
    kit.scroll("rows", width, height, style.GAP.mark, children),
  })
end

local function body(own: views.Detail, hand: string, width: number, height: number, actions: detail.Actions): UiNode
  local answer = own.response
  local room = height - style.CONTROL.sm - style.GAP.icon

  return ui.column({ key = hand, width = width, gap = style.GAP.icon, align = "stretch" }, {
    kit.code(`body{own.number}`, if answer then answer.lines else {}, width, room),
    kit.row("actions", detail.tools(own, actions, true)),
  })
end

local function picker(view: views.View, hand: views.Hand, height: number): UiNode
  local width = style.inside(view.width)

  return style.card("pick", {
    kit.row("top", {
      label.value(noctalia.tr(`compare.pick_{hand}`), { key = "words", maxWidth = width * 0.62 }),
      rows.filter(view),
    }),
    rows.draw(view, width, height - style.CONTROL.sm - style.GAP.block - 2 * style.GAP.card, {
      chosen = numberOf(view.state, hand),
      onPick = function(number)
        M.pick(view, number)
      end,
    }),
  }, style.GAP.block)
end

function M.draw(view: views.View, height: number, actions: detail.Actions): UiNode
  local state = view.state
  local width = style.inside(view.width)
  local hand = wanted(state)
  local compared = view.session.compared
  local head = style.CONTROL.sm + 2 * style.GAP.card
  local below = height - head - style.GAP.block

  if hand then
    return ui.column({ key = "compare", gap = style.GAP.block, align = "stretch" }, {
      style.card("sides", { heading(view, width) }),
      picker(view, hand, below),
    })
  end

  local sides = state.sides
  local isThere = sides ~= nil and sides[1].number == state.left and sides[2].number == state.right

  if sides == nil or not isThere then
    local isGone = compared ~= nil and compared.isGone or view.session.capture.state ~= "on"
    local words = if isGone then noctalia.tr("compare.gone") else ""

    return ui.column({ key = "compare", gap = style.GAP.block, align = "stretch" }, {
      style.card("sides", { heading(view, width) }),
      label.quiet(words, { key = "words", maxWidth = width }),
    })
  end

  local room = height - 4 * style.GAP.card - style.GAP.block
  local top = math.floor(room * TABLE_SHARE)
  local half = (width - style.GAP.block) / 2

  return ui.column({ key = "compare", gap = style.GAP.block, align = "stretch" }, {
    style.card("differences", {
      heading(view, width),
      differences(view, sides, width, top - style.CONTROL.sm - style.GAP.block),
    }, style.GAP.block),
    style.card("bodies", {
      ui.row({ key = "bodies", gap = style.GAP.block, align = "start" }, {
        body(sides[1], "left", half, room - top, actions),
        body(sides[2], "right", half, room - top, actions),
      }),
    }),
  })
end

return table.freeze(M)
