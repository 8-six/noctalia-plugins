--!strict
-- What the parts of the panel get to draw, and what it can ask for.

local client = require("../lib/client.luau")
local files = require("../lib/files.luau")
local network = require("../lib/network.luau")

export type Page = "choices" | "exits" | "devices" | "device" | "files"

export type Handlers = {
  send: (op: client.Op, value: string?) -> (),
  select: (id: string) -> (), -- a device, for its page
  show: (page: Page?) -> (), -- nil goes back
  search: (letters: string) -> (),
  copy: (words: string) -> (),
  browse: (folder: string) -> (),
  sendFile: (path: string) -> (), -- to the selected device
}

export type View = {
  network: network.Network,
  width: number, -- of the cards
  height: number, -- of the screen, without a warning at the top
  selected: string?, -- the id of a device
  page: Page?,
  query: string, -- of the search
  copied: string?, -- the words that were copied last
  folder: string, -- to choose a file from
  files: { files.File }?, -- that are in it; nil when nobody can read it
  handlers: Handlers,
}

return table.freeze({})
