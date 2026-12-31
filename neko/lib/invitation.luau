--!strict
-- What the clipboard gets. The passwords stay in the folder of the plugin: only a click reads them.

local files = require("./files.luau")
local room = require("./room.luau")

export type Copy = "link" | "invitation" | "admin"

local M = {}

-- nil when the room has no such thing.
function M.words(what: Copy, current: room.Room): string?
  local link = if current.record then current.record.shared else nil

  if what == "link" then
    return link
  end

  local found = files.passwords()

  if what == "admin" then
    return if found then found.admin else nil
  end

  local own = noctalia.getConfig("invite_message")
  local template = if type(own) == "string" and own ~= "" then own else noctalia.tr("invite.message")

  return if link then room.invitation(template, link, if found then found.guest else nil) else nil
end

function M.copy(what: Copy, current: room.Room): boolean
  local words = M.words(what, current)

  return words ~= nil and noctalia.copyToClipboard(words, "text/plain;charset=utf-8")
end

return table.freeze(M)
