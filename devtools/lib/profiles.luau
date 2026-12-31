--!strict
-- The profiles of the browsers that the plugin opens. One is there for as long as it is open. When it closes the user
-- keeps it or not, and one that a crash or a restart closed can go on.

local browsers = require("./browsers.luau")
local sessions = require("./session.luau")

export type Profile = {
  id: string,
  name: string,
  browser: string, -- of lib/browsers.luau, or "custom"
  binary: string, -- a path, for "custom"
  flags: string,
  proxy: string,
  language: string,
  isCaptured: boolean,
  isKept: boolean,
  state: sessions.ProfileState,
  slot: number, -- its port, counted from the first one of the plugin
  usedAt: number,
}
export type Mistake = "name" | "binary" | "proxy" | "socks"

local FIRST_SLOT = 2 -- after the page of mitmproxy and the terminal
local STATES: { [string]: boolean? } = { open = true, asking = true, interrupted = true, closed = true }

local M = { TERMINAL = "terminal", TERMINAL_SLOT = 1 }

-- What a file has, field by field, since anyone can edit it. nil without an id that can name a folder.
function M.restored(value: any): Profile?
  if type(value) ~= "table" or not string.find(tostring(value.id), "^p%d+$") then
    return nil
  end

  local function text(field: string): string
    return if type(value[field]) == "string" then value[field] else ""
  end

  return {
    id = value.id,
    name = if text("name") == "" then value.id else text("name"),
    browser = text("browser"),
    binary = text("binary"),
    flags = text("flags"),
    proxy = text("proxy"),
    language = text("language"),
    isCaptured = value.isCaptured == true,
    isKept = value.isKept == true,
    state = if STATES[text("state")] then value.state else "closed",
    slot = tonumber(value.slot) or FIRST_SLOT,
    usedAt = tonumber(value.usedAt) or 0,
  }
end

function M.list(value: any): { Profile }
  local list: { Profile } = {}

  for _, entry in if type(value) == "table" then value else {} do
    local profile = M.restored(entry)

    if profile then
      table.insert(list, profile)
    end
  end

  return list
end

function M.find(list: { Profile }, id: string?): Profile?
  for _, profile in list do
    if profile.id == id then
      return profile
    end
  end

  return nil
end

local function isTaken(list: { Profile }, field: string, value: any): boolean
  for _, profile in list do
    if (profile :: any)[field] == value then
      return true
    end
  end

  return false
end

-- The first number from `from` that no profile has.
local function free(list: { Profile }, field: string, from: number, format: (number) -> any): any
  local number = from

  while isTaken(list, field, format(number)) do
    number += 1
  end

  return format(number)
end

local function itself(number: number): number
  return number
end

-- A clean one, not in the list yet.
function M.new(list: { Profile }, browser: string, isCaptured: boolean): Profile
  return {
    id = free(list, "id", 1, function(number)
      return `p{number}`
    end),
    name = free(list, "name", 1, function(number)
      return if number == 1 then browser else `{browser}-{number}`
    end),
    browser = browser,
    binary = "",
    flags = "",
    proxy = "",
    language = "",
    isCaptured = isCaptured,
    isKept = false,
    state = "closed",
    slot = free(list, "slot", FIRST_SLOT, itself),
    usedAt = 0,
  }
end

-- What keeps a profile from being opened, or nil.
function M.mistake(profile: Profile): Mistake?
  local proxy = browsers.proxy(profile.proxy)

  if noctalia.string.trim(profile.name) == "" then
    return "name"
  elseif profile.browser == browsers.CUSTOM and not string.find(profile.binary, "^/") then
    return "binary"
  elseif profile.proxy ~= "" and proxy == nil then
    return "proxy"
  elseif proxy and profile.isCaptured and string.find(proxy.scheme, "^socks") then
    return "socks" -- mitmproxy goes out through HTTP proxies only
  end

  return nil
end

-- After a start of the service: `open` has the ids whose browser still runs. Says whether something changed.
function M.reconcile(list: { Profile }, open: { [string]: boolean? }, isStart: boolean, now: number): boolean
  local hasChanged = false

  for _, profile in list do
    if open[profile.id] and profile.state ~= "open" then
      profile.state, hasChanged = "open", true
    elseif not open[profile.id] and profile.state == "open" then
      profile.state = if isStart then "interrupted" elseif profile.isKept then "closed" else "asking"
      profile.usedAt, hasChanged = now, true
    end
  end

  return hasChanged
end

-- What the others may see of it.
function M.public(profile: Profile): sessions.Profile
  return {
    id = profile.id,
    name = profile.name,
    browser = profile.browser,
    proxy = browsers.proxyName(profile.proxy),
    language = profile.language,
    isCaptured = profile.isCaptured,
    state = profile.state,
    usedAt = profile.usedAt,
  }
end

return table.freeze(M)
