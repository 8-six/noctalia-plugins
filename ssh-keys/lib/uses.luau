--!strict
-- What ssh and git wrote down about the keys they used.

local address = require("./address.luau")
local book = require("./book.luau")

export type What = "fetch" | "push" | "commit" | "tag" | "connect"

export type Use = {
  at: number, -- seconds
  kind: "account" | "server" | "none",
  id: string,
  what: What,
  name: string, -- of the repository or the server
  remote: string, -- to make a rule from; "" for the others
}

local FIELDS = 6
local WHATS: { [string]: boolean? } = { fetch = true, push = true, commit = true, tag = true, connect = true }

local M = {}

local function nameOf(kind: string, what: string, to: string, path: string): (string, string)
  if what == "commit" or what == "tag" then
    local found = address.parse(to)

    return if found and found.path ~= "" then found.path else path, ""
  elseif path == "" then
    return string.match(to, "@([^@]*)$") or to, ""
  end

  local plain = string.gsub(path, "^'(.*)'$", "%1")
  plain = string.gsub(string.gsub(plain, "^/", ""), "%.git$", "")

  return plain, if kind == "none" then `{to}:{plain}` else ""
end

local function parse(line: string): Use?
  local fields = string.split(line, "\t")
  local at, kind, id, what = tonumber(fields[1]), fields[2], fields[3], fields[4]

  if #fields ~= FIELDS or at == nil or not WHATS[what] then
    return nil
  elseif kind ~= "account" and kind ~= "server" and kind ~= "none" then
    return nil
  end

  local name, remote = nameOf(kind, what, fields[5], fields[6])

  return { at = at, kind = kind :: any, id = id, what = what :: any, name = name, remote = remote }
end

local function isSame(a: Use, b: Use): boolean
  return a.kind == b.kind and a.id == b.id and a.what == b.what and a.name == b.name
end

-- The newest first, and those of one kind in a row as one. What has a rule by now needs none, and what belonged to an
-- account that is gone is left out.
function M.read(content: string, shown: book.Book, most: number): { Use }
  local lines = string.split(content, "\n")
  local found: { Use } = {}

  for i = #lines, 1, -1 do
    local use = parse(lines[i])
    local last = found[#found]

    if use and not (last and isSame(last, use)) and M.isKnown(use, shown) then
      table.insert(found, use)
    end

    if #found >= most then
      break
    end
  end

  return found
end

function M.isKnown(use: Use, shown: book.Book): boolean
  if use.kind == "account" then
    return book.find(shown.accounts, use.id) ~= nil
  elseif use.kind == "server" then
    return book.find(shown.servers, use.id) ~= nil
  end

  local found = address.parse(use.remote)

  return found ~= nil and book.accountFor(shown, found) == nil
end

-- Of one account, or of all the servers.
function M.of(uses: { Use }, kind: string, id: string?): { Use }
  local found: { Use } = {}

  for _, use in uses do
    if use.kind == kind and (id == nil or use.id == id) then
      table.insert(found, use)
    end
  end

  return found
end

-- The last lines of a file that got long.
function M.shortened(content: string, most: number): string?
  local lines = string.split(content, "\n")

  return if #lines > 2 * most then table.concat(lines, "\n", #lines - most, #lines) else nil
end

return table.freeze(M)
