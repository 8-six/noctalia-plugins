--!strict
-- What the plugin keeps in its folder. The one with the passwords of the room is closed to other users, since the
-- files in it are open for the browser, which is another user in the container of Docker.

local plan = require("./plan.luau")
local storage = require("../shared/storage.luau")

local PRIVATE = "private"

local M = { ROOM = "room.json", PAGES = "pages.json", PASSWORDS = "passwords.json", FIREWALL = "firewall.json" }

function M.folder(): string?
  local folder = noctalia.pluginDataDir()

  return if folder then `{folder}/{PRIVATE}` else nil
end

-- The passwords that the open room took, which the settings may no longer have.
function M.passwords(): { admin: string, guest: string }?
  local settings = storage.read(`{PRIVATE}/{plan.SETTINGS_FILE}`)
  local member = if type(settings) == "table" then settings.member else nil
  local users = if type(member) == "table" then member.multiuser else nil

  if type(users) ~= "table" or type(users.admin_password) ~= "string" then
    return nil
  end

  return { admin = users.admin_password, guest = tostring(users.user_password) }
end

return table.freeze(M)
