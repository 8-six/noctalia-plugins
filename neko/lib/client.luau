--!strict
-- How an entry reads the room the service published, and asks for a change.

local keys = require("./keys.luau")
local mirror = require("../shared/mirror.luau")
local room = require("./room.luau")

export type Op =
  "refresh"
  | "up" -- with the name of an image; restarts a room that is open
  | "down"
  | "update" -- downloads the newest image and restarts with it
  | "cancel" -- the download
  | "open" -- in the browser of this computer
  | "check" -- what this computer has
  | "fix" -- with the name of a Fix, through polkit
  | "forget" -- the saved logins of an image
  | "remove" -- the image with an id
  | "logs"
  | "dismiss" -- the last problem

export type Command = { op: Op, value: string?, t: number }

local M = {}

-- nil until the service has published for the first time.
function M.room(): room.Room?
  return mirror.get(keys.ROOM)
end

function M.openPanel()
  if noctalia.state.get(keys.PANEL_OPEN) ~= true then
    noctalia.togglePanel(keys.PANEL_ID)
  end
end

function M.send(op: Op, value: string?)
  local command: Command = { op = op, value = value, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

return table.freeze(M)
