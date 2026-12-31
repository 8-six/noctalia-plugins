--!strict
-- What the plugin keeps in its data folder. PRIVATE is closed to other users: it has what was captured, the profiles
-- and the requests, any of which can hold a password.

local PRIVATE = "private"

local M = {
  PRIVATE = PRIVATE,
  DETAIL = `{PRIVATE}/detail.json`, -- the request that is open in a panel, from bridge/bridge.py
  WANTED = `{PRIVATE}/wanted.json`, -- the text to find, on its way from the panel to the service
  FOUND = `{PRIVATE}/found.json`, -- where it is, from bridge/bridge.py
  COMPARED = `{PRIVATE}/compared.json`, -- two requests, from there too
  RULES = `{PRIVATE}/rules.json`,
  LOG = `{PRIVATE}/log.txt`, -- the last lines of the container that is open
  PROXIES = `{PRIVATE}/proxies.json`,
  PROFILES = `{PRIVATE}/profiles.json`,
  FORM = `{PRIVATE}/form.json`, -- a profile on its way from the panel to the service
  BOOK = `{PRIVATE}/requests.json`,
  HANDED = `{PRIVATE}/handed.json`, -- a captured request on its way to the HTTP client
  SENDING = `{PRIVATE}/sending.json`, -- a request on its way from the panel to the service
  RECIPES = "recipes.json", -- the steps of the converter that were kept
  QR = `{PRIVATE}/qr`, -- an image each, since the shell keeps one that it has read
  LIVE = `{PRIVATE}/live.json`, -- the addresses of WebSocket and SSE, and what was sent
  TALKING = `{PRIVATE}/talking.json`, -- one of them on its way from the panel to the service
  SAYING_NOW = `{PRIVATE}/saying.json`, -- a message on that way
  MESSAGES = `{PRIVATE}/messages.json`, -- the beginnings of the last ones
  MESSAGE = `{PRIVATE}/message.json`, -- the whole of the one that is open
  HEADERS = `{PRIVATE}/response.headers`,
  BODY = `{PRIVATE}/response.body`,
  AUTHORITY = "authority", -- the certificates of mitmproxy
  TOOLS = "tools", -- what was downloaded
  CHOICES = "tools.json",
}

function M.cookies(profile: string): string
  return `{PRIVATE}/cookies-{profile}.json`
end

function M.profile(profile: string): string
  return `profiles/{profile}`
end

-- nil without a data folder.
function M.path(name: string): string?
  local folder = noctalia.pluginDataDir()

  return if folder then `{folder}/{name}` else nil
end

return table.freeze(M)
