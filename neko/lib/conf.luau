--!strict
-- What the plugin needs of neko.conf: the browser to start with and the passwords. The program itself checks the file.

export type Conf = { image: string?, adminPassword: string?, userPassword: string? }
export type Read = (path: string) -> string?

local MAX_DEPTH = 8 -- as in neko

local M = {}

-- `base` is a variable of the XDG specification, which says to ignore a relative path.
function M.folder(base: string?, fallback: string): string
  return `{if base and string.sub(base, 1, 1) == "/" then base else fallback}/neko`
end

local function included(path: string, value: string): string
  return if string.sub(value, 1, 1) == "/" then value else `{string.match(path, "^(.*)/") or ""}/{value}`
end

local function readInto(conf: Conf, path: string, read: Read, depth: number)
  local content = if depth <= MAX_DEPTH then read(path) else nil

  for line in string.gmatch(content or "", "[^\r\n]+") do
    local key, value = string.match(line, "^%s*([%w_]+)%s+(.-)%s*$")

    if key == "include" and value then
      readInto(conf, included(path, value), read, depth + 1)
    elseif key == "image" then
      conf.image = value
    elseif key == "admin_password" then
      conf.adminPassword = value
    elseif key == "user_password" then
      conf.userPassword = value
    end
  end
end

-- The last of each option counts. A missing file gives none.
function M.read(path: string, read: Read): Conf
  local conf: Conf = {}
  readInto(conf, path, read, 0)

  return conf
end

return table.freeze(M)
