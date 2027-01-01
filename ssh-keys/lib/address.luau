--!strict
-- What a remote, a link of a browser or a few typed words stand for: a host, and the path on it.

export type Address = { host: string, path: string, user: string, port: number? }

local GIT, GITHUB = "git", "github.com"
local HOST, PATH, USER = "^[%w_][%w_%.%-]*$", "^[%w_%.~+@%-/]*$", "^[%w_][%w_%.%-]*$"
local MOST_PORT = 65535

local M = { GITHUB = GITHUB }

-- What a page of the site adds to the repository.
local function repository(host: string, path: string): string
  local page = string.find(path, "/-/", 1, true)

  if page then
    return string.sub(path, 1, page - 1)
  end

  return if host == GITHUB then string.match(path, "^[^/]+/[^/]+") or path else path
end

local function cleaned(host: string, path: string): string
  local bare = string.match(path, "^[^?#]*") or ""
  bare = string.gsub(string.gsub(bare, "/+", "/"), "^/", "")
  bare = string.gsub(string.gsub(bare, "/$", ""), "%.git$", "")

  return repository(host, bare)
end

local function address(host: string, path: string, user: string?, port: string?): Address?
  local name, number = string.lower(host), if port then tonumber(port) else nil
  local found: Address = { host = name, path = cleaned(name, path), user = user or GIT, port = number }

  if not string.find(name, HOST) or not string.find(found.path, PATH) or not string.find(found.user, USER) then
    return nil
  elseif string.find(found.path, "..", 1, true) or number and (number < 1 or number > MOST_PORT) then
    return nil
  end

  return found
end

-- With a scheme. The port of a web address is not the one of ssh, and its user is not one of ssh either.
local function ofUrl(scheme: string, rest: string): Address?
  local authority, path = string.match(rest, "^([^/]+)(.*)$")

  if authority == nil then
    return nil
  end

  local user, place = string.match(authority, "^(.*)@([^@]*)$")
  local host, port = string.match(place or authority, "^(.-):(%d+)$")
  local isSsh = scheme == "ssh" or scheme == "git+ssh"

  return address(host or place or authority, path or "", if isSsh then user else nil, if isSsh then port else nil)
end

-- As scp and ssh take it, or as it is read aloud.
local function ofWords(text: string): Address?
  local user, place = string.match(text, "^([^@/:]+)@(.+)$")
  local target = place or text
  local host, path = string.match(target, "^([^/:]+):(.*)$")

  if host and path then
    local port = string.match(path, "^%d+$")

    return address(host, if port then "" else path, user, port)
  end

  host, path = string.match(target, "^([^/]+)(.*)$")

  -- A word alone is somebody on GitHub, and so is what has a slash after a name without a dot.
  if host and user == nil and not string.find(host, ".", 1, true) then
    return address(GITHUB, text)
  end

  return if host then address(host, path or "", user) else nil
end

function M.parse(words: string): Address?
  local text = string.match(words, "^%s*(.-)%s*$") or ""
  local scheme, rest = string.match(text, "^([%a+]+)://(.*)$")

  if text == "" then
    return nil
  end

  return if scheme then ofUrl(string.lower(scheme), rest or "") else ofWords(text)
end

function M.text(found: Address): string
  local port = if found.port then `:{found.port}` else ""
  local path = if found.path == "" then "" else `/{found.path}`

  return `{found.host}{port}{path}`
end

-- What `git clone` takes.
function M.remote(found: Address): string
  return if found.port
    then `ssh://{found.user}@{found.host}:{found.port}/{found.path}.git`
    else `{found.user}@{found.host}:{found.path}.git`
end

function M.isSame(a: Address, b: Address): boolean
  return a.host == b.host and a.port == b.port and a.path == b.path
end

-- How many names the path has. None is the whole host, one is an organization.
function M.depth(found: Address): number
  return if found.path == "" then 0 else #string.split(found.path, "/")
end

return table.freeze(M)
