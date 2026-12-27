--!strict
-- A drag in two directions. Only ui.slider reports a drag while it happens, and only along its own axis.
-- So an invisible one lies over the area and turns a quarter after each report. Each axis has its own half
-- of the range, which tells the reports apart even when one arrives late.

local style = require("./style.luau")

export type Axis = "x" | "y"

type Props = {
  key: string,
  x: number, -- of the area, on the plane whose positions are reported
  y: number,
  width: number,
  height: number,
  axis: Axis, -- the one to hear next: "x" at rest
  onMove: (axis: Axis, position: number) -> (),
  onRelease: () -> (),
}

local REACH, BEFORE = 3000, 600 -- of each axis, and how much of it lies before 0
local THICKNESS, PADDING = style.CONTROL.md, 2 -- the host's own
local LENGTH = 2 * (REACH + PADDING)

local M = {}

function M.area(props: Props): UiNode
  local isAcross = props.axis == "x"

  local slider = ui.slider({
    key = "slider",
    flexGrow = 1,
    controlSize = "md",
    min = 0,
    max = 2 * REACH,
    step = 1,
    onChange = function(value)
      local at = tonumber(value)

      if at == nil then
        return
      elseif at < REACH then
        props.onMove("x", at - BEFORE)
      else
        props.onMove("y", at - REACH - BEFORE)
      end
    end,
    onDragEnd = props.onRelease,
  })

  return ui.row({ key = props.key, width = props.width, height = props.height, clip = true, align = "start" }, {
    ui.row({
      key = "track",
      width = LENGTH,
      height = THICKNESS,
      align = "start",
      opacity = 0,
      rotation = if isAcross then 0 else 90,
      scaleY = (if isAcross then props.height else props.width) / THICKNESS,
      translateX = if isAcross then -(PADDING + BEFORE + props.x) else (props.width - LENGTH) / 2,
      translateY = if isAcross then (props.height - THICKNESS) / 2 else -BEFORE - props.y - THICKNESS / 2,
    }, { slider }),
  })
end

return table.freeze(M)
