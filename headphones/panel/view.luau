--!strict
-- What the parts of the panel get: the headphones on screen and what the user can do with them.

local headset = require("../lib/headset.luau")

export type Page = "main" | "equalizer" | "buttons" | "more"
export type Setting = { key: string, value: any }

export type View = {
  current: headset.Headset,
  width: number,
  dragged: Setting?, -- a slider that moves, before it is let go
  change: (string, any) -> (), -- asks first when it restarts the headphones
  drag: (string, any) -> (),
  drop: () -> (),
  show: (Page) -> (),
  hasCopied: boolean, -- since the page opened
  copy: (string) -> (),
}

local M = {}

-- The value to draw: the one under the pointer, or what the headphones have.
function M.value(view: View, key: string): any
  local dragged = view.dragged

  return if dragged and dragged.key == key then dragged.value else (view.current.state :: any)[key]
end

return table.freeze(M)
