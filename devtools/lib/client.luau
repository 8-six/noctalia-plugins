--!strict
-- How an entry reads what the service published, and asks for a change.

local flows = require("./flows.luau")
local keys = require("./keys.luau")
local mirror = require("../shared/mirror.luau")
local sessions = require("./session.luau")

export type Op =
  "look" -- for the tools again
  | "use" -- "tool way", for a tool that has several
  | "point" -- "tool path"
  | "get" -- "tool way": downloads the file or the image
  | "remove" -- "tool way"
  | "cancel" -- the download
  | "start" -- the capture
  | "stop"
  | "record" -- "on" or "off"
  | "clear"
  | "detail" -- with the number of a flow
  | "find" -- the text in files.WANTED
  | "compare" -- "number number"
  | "rules" -- those in files.RULES changed
  | "har"
  | "web" -- the page of mitmproxy
  | "terminal"
  | "open" -- a clean browser, with its id
  | "resume" -- with the id of a profile
  | "close"
  | "keep"
  | "discard"
  | "save" -- the profile in files.FORM
  | "send" -- the request in files.SENDING
  | "trim" -- the request in files.SENDING
  | "abort"
  | "talk" -- opens the address in files.TALKING, over WebSocket or as server-sent events
  | "say" -- the message in files.SAYING_NOW
  | "message" -- leaves the one with this number in files.MESSAGE
  | "hush" -- forgets the messages
  | "hang" -- ends the talk
  | "host" -- with its name or a link to it
  | "resolve" -- asks other servers for the name of that host
  | "proxies" -- those in files.PROXIES changed
  | "try" -- the proxy with this id, or all of them
  | "containers" -- looks at them
  | "log" -- of the container with this id, or none
  | "act" -- "start id", "stop id" or "restart id"
  | "enter" -- a terminal in the container with this id
  | "computer" -- looks at what it has open
  | "finish" -- "pid program"
  | "dismiss" -- the last problem

export type Command = { op: Op, value: string?, t: number }

local EMPTY = sessions.empty()

local M = {}

function M.session(): sessions.Session
  return mirror.get(keys.SESSION) or EMPTY
end

function M.flows(): { flows.Flow }
  return mirror.get(keys.FLOWS) or {}
end

function M.send(op: Op, value: string?)
  local command: Command = { op = op, value = value, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

return table.freeze(M)
