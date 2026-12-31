--!strict
-- What the parts of the panel get to draw, and what they can ask for.

local client = require("../lib/client.luau")
local room = require("../lib/room.luau")

export type Page = "browsers" | "tools"
export type Copy = "link" | "invitation" | "admin" | "fix"

export type Handlers = {
  send: (op: client.Op, value: string?) -> (),
  show: (page: Page?) -> (), -- nil goes back
  pick: (image: string) -> (), -- the browser to start
  confirm: (isAsked: boolean) -> (), -- before closing a room with people in it
  copy: (what: Copy) -> (),
  edit: () -> (), -- neko.conf
}

export type View = {
  room: room.Room,
  width: number, -- of the cards
  height: number, -- of the screen
  page: Page?,
  picked: string, -- the image to start
  isConfirming: boolean,
  copied: Copy?,
  angle: number, -- of what turns while something works, in degrees
  handlers: Handlers,
}

return table.freeze({})
