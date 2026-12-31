--!strict
-- Two captured requests: what one client does that the other does not.

local comparison = require("../lib/comparison.luau")
local detail = require("./detail.luau")
local flows = require("../lib/flows.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local rows = require("./table.luau")
local rowsUi = require("../ui/rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local NAME, SIDE = 88, 16 -- how wide the name of a row is, and the number of its side
local LINE, ROW = 26, 42
local TABLE_SHARE = 0.5 -- of the height, for what is compared above the body
local HANDS: { views.Hand } = { "left", "right" }
local LETTER = 7 -- how wide one of the small ones is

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
  local room = width - style.text(SIDE) - style.CONTROL.sm - 2 * style.SPACE.sm

  return ui.row({ key = hand, gap = style.SPACE.sm, align = "center" }, {
    label.cell(style.text(SIDE), "start", label.quiet(if hand == "left" then "1" else "2")),
    label.value(if flow then `{flow.method} {flow.path}` else noctalia.tr(`compare.{hand}`), {
      key = "words",
      fontFamily = if flow then style.FONT else nil,
      fontSize = style.TYPE.dense,
      color = if flow then nil else "on_surface_variant",
      maxWidth = room,
    }),
    kit.space(),
    kit.toggle("choose", "pencil", noctalia.tr("compare.choose"), isPicking, function()
      view.update(function(state)
        state.picking = if state.picking == hand then nil else hand
      end)
    end),
  })
end

local function nameOf(row: comparison.Row): string
  return if row.isHeader then row.key else noctalia.tr(`compare.row.{row.key}`)
end

local function shownValue(row: comparison.Row, value: string): string
  if value == "" then
    return noctalia.tr("compare.absent")
  end

  return if row.key == "size" and not row.isHeader then text.size(tonumber(value)) else value
end

-- A name with the two values under each other: both are long, and what differs is easier to see in line.
local function item(row: comparison.Row, width: number): rowsUi.Item
  local name = style.text(NAME)
  local room = width - name - style.text(SIDE) - 2 * style.SPACE.sm

  local function value(mark: string, content: string): UiNode
    return ui.row({ key = mark, gap = style.SPACE.sm, align = "center" }, {
      label.cell(style.text(SIDE), "end", label.quiet(mark, { fontSize = style.TYPE.mini })),
      label.value(shownValue(row, content), {
        key = "value",
        fontFamily = style.FONT,
        fontSize = style.TYPE.mini,
        color = if content == "" then "on_surface_variant" else nil,
        maxWidth = room,
      }),
    })
  end

  local left, right = comparison.near(row.left, row.right, room // style.text(LETTER))
  local id = `{if row.isHeader then "header" else "row"}{row.key}`
  local cell = label.cell(name, "start", label.quiet(nameOf(row)))

  if row.isSame then
    return rowsUi.item(id, style.text(LINE), { cell, value("=", row.left) }, false)
  end

  return rowsUi.item(id, style.text(ROW), {
    cell,
    ui.column({ key = "values", align = "start" }, { value("1", left), value("2", right) }),
  }, false)
end

local function countSame(list: { comparison.Row }): number
  local count = 0

  for _, row in list do
    count += if row.isSame then 1 else 0
  end

  return count
end

local function differences(view: views.View, sides: { views.Detail }, height: number): (views.Part, number)
  local list = comparison.rows(sides[1].side, sides[2].side)
  local same, showsSame = countSame(list), view.state.showsSame
  local items: { rowsUi.Item } = {}

  for _, row in list do
    if showsSame or not row.isSame then
      table.insert(items, item(row, view.width - tokens.SCROLL_GUTTER))
    end
  end

  local words = noctalia.trp("compare.same", same)
  local taken = math.min(rowsUi.heightOf(items), height)
  local part: views.Part = {
    key = "differences",
    children = {
      kit.title(noctalia.trp("compare.different", #list - same), view.width, nil, {
        kit.button({
          key = "same",
          text = if showsSame then noctalia.tr("compare.hide") else words,
          variant = "ghost",
          isEnabled = same > 0,
          onClick = function()
            view.update(function(state)
              state.showsSame = not showsSame
            end)
          end,
        }),
      }),
      rowsUi.list("rows", view.width, height, items),
    },
    gap = style.GAP.icon,
  }

  return part, taken + style.CONTROL.sm + style.GAP.icon
end

local function body(view: views.View, sides: { views.Detail }, height: number, actions: detail.Actions): views.Part
  local hand = view.state.shownBody
  local own = sides[if hand == "left" then 1 else 2]
  local answer = own.response
  local names: { kit.View } = {}

  for i, name in HANDS do
    names[i] = { id = name, words = noctalia.tr("compare.body", { number = i }) }
  end

  local children = {
    kit.views("which", names, hand, function(id)
      view.update(function(state)
        state.shownBody = id :: views.Hand
      end)
    end),
    kit.space(),
  }
  local tools = detail.tools(own, actions)
  local room = math.max(style.CONTROL.lg, height - style.CONTROL.sm - style.SPACE.sm)

  return {
    key = "body",
    children = {
      kit.row("top", table.move(tools, 1, #tools, #children + 1, children)),
      kit.code(`body{own.number}`, if answer then answer.lines else {}, view.width, room),
    },
    gap = style.SPACE.sm,
  }
end

local function picker(view: views.View, hand: views.Hand, height: number): views.Part
  return {
    key = "pick",
    children = {
      rows.filter(view),
      rows.draw(view, view.width, height - style.CONTROL.sm - style.SPACE.sm, {
        chosen = numberOf(view.state, hand),
        onPick = function(number)
          M.pick(view, number)
        end,
      }),
    },
    gap = style.SPACE.sm,
  }
end

function M.draw(view: views.View, height: number, actions: detail.Actions): { views.Part }
  local state = view.state
  local hand = wanted(state)
  local compared, sides = view.session.compared, state.sides
  local below = height - 2 * style.CONTROL.sm - view.between
  local parts: { views.Part } = {
    { key = "sides", children = { side(view, "left", view.width), side(view, "right", view.width) }, gap = 0 },
  }

  if hand then
    parts[2] = picker(view, hand, below)
  elseif sides and sides[1].number == state.left and sides[2].number == state.right then
    local room = below - view.between
    local first, taken = differences(view, sides, room * TABLE_SHARE // 1)
    parts[2], parts[3] = first, body(view, sides, room - taken, actions)
  elseif (compared and compared.isGone) or view.session.capture.state ~= "on" then
    parts[2] = { key = "gone", children = { kit.note("words", noctalia.tr("compare.gone"), view.width) } }
  end

  return parts
end

return table.freeze(M)
