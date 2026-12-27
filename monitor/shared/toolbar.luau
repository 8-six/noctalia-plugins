--!strict
-- The right side of a panel's header: a short message, and the buttons for arranging. The left side belongs to the plugin.

local board = require("./board.luau")

export type Notice = { message: string, isError: boolean, opacity: number, action: { label: string, run: () -> () }? }

export type Props = {
  board: board.Board,
  notice: Notice?,
  width: number, -- of the panel
  fontSize: number,
  gap: number,
  buttons: { UiNode }, -- what stands there while nobody arranges
  arrange: { onAdd: (() -> ())?, onReset: () -> () }?, -- nil on a screen without the cards; `onAdd` without one to add
}

local NOTICE_PART = 0.45 -- of the width, at most

local M = {}

function M.button(key: string, glyph: string, tooltip: string, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    variant = "ghost",
    controlSize = "sm",
    tooltip = tooltip,
    onClick = onClick,
  })
end

function M.arrangeButton(self: board.Board): UiNode
  return M.button("arrange", "layout-dashboard", noctalia.tr("arrange.hint"), function()
    board.toggle(self)
  end)
end

local function message(props: Props, words: string, color: string, opacity: number): UiNode
  -- A long one is cut, and the row has it whole.
  return ui.row({ key = "message", opacity = opacity, align = "center", tooltip = words }, {
    ui.label({
      text = words,
      fontSize = props.fontSize,
      color = color,
      maxLines = 1,
      maxWidth = props.width * NOTICE_PART,
    }),
  })
end

local function said(props: Props, notice: Notice): { UiNode }
  local nodes =
    { message(props, notice.message, if notice.isError then "error" else "on_surface_variant", notice.opacity) }
  local action = notice.action

  if action then
    table.insert(
      nodes,
      ui.button({
        key = "undo",
        text = action.label,
        fontSize = props.fontSize,
        variant = "ghost",
        controlSize = "sm",
        onClick = action.run,
      })
    )
  end

  return nodes
end

local function arranging(self: board.Board, onAdd: (() -> ())?, onReset: () -> ()): { UiNode }
  local buttons: { UiNode } = {}

  if onAdd then
    table.insert(buttons, M.button("add", "plus", noctalia.tr("arrange.add"), onAdd))
  end

  table.insert(buttons, M.button("reset", "restore", noctalia.tr("arrange.reset"), onReset))
  table.insert(
    buttons,
    M.button("done", "check", noctalia.tr("arrange.done"), function()
      board.toggle(self)
    end)
  )

  return buttons
end

function M.draw(props: Props): UiNode
  local obstacle = board.obstacle(props.board)
  local children: { UiNode } = {}

  if obstacle then
    local color = if obstacle == "full" then "error" else "on_surface_variant"
    children = { message(props, noctalia.tr(if obstacle == "full" then "arrange.full" else "arrange.grow"), color, 1) }
  elseif props.notice then
    children = said(props, props.notice)
  end

  local arrange = props.arrange
  local buttons = if arrange and props.board.isArranging
    then arranging(props.board, arrange.onAdd, arrange.onReset)
    else props.buttons
  table.insert(children, ui.row({ key = "buttons", align = "center" }, buttons))

  return ui.row({ key = "toolbar", gap = props.gap, align = "center" }, children)
end

return table.freeze(M)
