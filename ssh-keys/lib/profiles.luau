--!strict
-- Who the names on GitHub are: an account of somebody or an organization, and the picture of each.

local address = require("./address.luau")
local book = require("./book.luau")

export type Kind = "user" | "organization" | "none" -- "none" for a name that nobody has
export type Profile = {
  kind: Kind,
  at: number, -- seconds, when it was asked
  picture: string, -- its address
  photo: string?, -- the file, once it is here
}

export type Profiles = { [string]: Profile? } -- by the name in small letters

local NAME = "^[%w][%w%-]*$"
local NOREPLY = "^(.+)@users%.noreply%.github%.com$"
local PICTURE = "^https://avatars%.githubusercontent%.com/[%w/%?=&%-_]+$"
local WEEK, SIZE = 7 * 86400, 128 -- px, for a mark on a large screen
local KINDS: { [string]: Kind? } = { User = "user", Organization = "organization", Bot = "user" }

local M = {}

-- The name of a path on GitHub, as the keys of Profiles have it.
function M.nameOf(place: address.Address): string?
  local name = string.match(place.path, "^[^/]+")

  return if place.host == address.GITHUB and name and string.find(name, NAME) then string.lower(name) else nil
end

-- Who an account is on GitHub: as its e-mail or a name with "@" says, as the site greeted it, or the first address that
-- is somebody. An account only for an organization looks like it.
function M.loginOf(one: book.Account, profiles: Profiles, greeted: string?): string?
  local private = string.match(string.lower(one.mail), NOREPLY)
  local named = string.match(one.name, "^@(.+)$") or greeted
  local login = if private then string.match(private, "^%d+%+(.+)$") or private else named

  if login and string.find(login, NAME) then
    return string.lower(login)
  end

  local organization: string? = nil

  for _, place in one.places do
    local name = M.nameOf(place)
    local profile = if name then profiles[name] else nil

    if profile and profile.kind == "user" then
      return name
    elseif profile and profile.kind == "organization" then
      organization = organization or name
    end
  end

  return organization
end

function M.isOld(profile: Profile?, now: number): boolean
  return profile == nil or now - profile.at > WEEK
end

-- What api.github.com said, or nil for an answer that says nothing about the name.
function M.parse(status: number, body: any, now: number): Profile?
  if status == 404 then
    return { kind = "none", at = now, picture = "" }
  elseif status ~= 200 or type(body) ~= "table" or KINDS[body.type] == nil then
    return nil
  end

  local picture = if type(body.avatar_url) == "string" then body.avatar_url else ""

  local profile: Profile = {
    kind = KINDS[body.type] :: any,
    at = now,
    picture = if string.find(picture, PICTURE) then picture else "",
  }

  return profile
end

function M.pictureUrl(profile: Profile): string
  return `{profile.picture}{if string.find(profile.picture, "?", 1, true) then "&" else "?"}s={SIZE}`
end

-- Only what can be used of a file that anyone may have edited.
function M.normalize(raw: any): Profiles
  local found: Profiles = {}

  for name, saved in if type(raw) == "table" then raw else {} do
    local isFine = type(name) == "string" and string.find(name, NAME) ~= nil and type(saved) == "table"

    if isFine and (saved.kind == "user" or saved.kind == "organization" or saved.kind == "none") then
      local profile: Profile = {
        kind = saved.kind,
        at = tonumber(saved.at) or 0,
        picture = if type(saved.picture) == "string" and string.find(saved.picture, PICTURE) then saved.picture else "",
      }
      found[name] = profile
    end
  end

  return found
end

return table.freeze(M)
