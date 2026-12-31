--!strict
-- What the parts of the panel get to draw, and what they can ask for.

local client = require("../lib/client.luau")
local invitation = require("../lib/invitation.luau")
local room = require("../lib/room.luau")

export type Page = "browsers" | "tools"

export type Handlers = {
  send: (op: client.Op, value: string?) -> (),
  show: (page: Page?) -> (), -- nil goes back
  pick: (image: string) -> (), -- the browser to start
  confirm: (isAsked: boolean) -> (), -- before closing a room with people in it
  copy: (what: invitation.Copy) -> (),
  askForget: (image: string?) -> (), -- before the saved logins of a browser go
}

export type View = {
  room: room.Room,
  width: number, -- of the cards
  height: number, -- of the screen
  page: Page?,
  picked: string, -- the image to start
  isConfirming: boolean,
  forgetting: string?, -- the browser whose saved logins would go
  copied: invitation.Copy?,
  angle: number, -- of what turns while something works, in degrees
  handlers: Handlers,
}

return table.freeze({})
