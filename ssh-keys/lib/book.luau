--!strict
-- The accounts, the servers and the choices of the user, and which of them an address belongs to.

local address = require("./address.luau")

export type Key = { kind: string, blob: string, name: string } -- a public key, as the agent of 1Password has it

-- `signs` is the blob of a key, SAME for the one that logs in, or NONE.
export type Account = {
  id: string,
  name: string,
  author: string, -- of the commits
  mail: string,
  key: string, -- the blob of the one that logs in
  signs: string,
  places: { address.Address },
  color: string, -- a role of the theme, or #rrggbb
  glyph: string, -- "" for the letters
  letters: string, -- "" for the first ones of the name
}

export type Server = {
  id: string,
  hosts: { string }, -- patterns of ssh
  user: string,
  port: number?,
  key: string,
  jump: string,
  forwards: boolean, -- the agent
}

export type Policy = "leave" | "block" | "account"

export type Choices = {
  isOn: boolean, -- the lines in the files of the user
  policy: Policy,
  fallback: string, -- the id of an account, for the policy
  rewritesHttps: boolean,
  signsCommits: boolean,
  signsTags: boolean,
  recordsUses: boolean,
}

-- `keys` are all that were seen, so that a key has its name while 1Password is closed.
export type Book = { accounts: { Account }, servers: { Server }, keys: { Key }, choices: Choices }
export type Problem = "name" | "author" | "mail" | "key" | "places" | "hosts" | "user" | "port" | "jump"

local SAME, NONE = "same", "none"
local COLORS = { "secondary", "primary", "tertiary" }
local PATTERN, USER, JUMP = "^!?[%w_%*%?][%w_%.%-%*%?:]*$", "^[%w_][%w_%.%-]*$", "^[%w_%[][%w_%.%-@:,%[%]]*$"
local COLOR, GLYPH = "^#%x%x%x%x%x%x$", "^[%w%-]+$"
local MOST_PORT = 65535

local M = { SAME = SAME, NONE = NONE, COLORS = COLORS }

function M.empty(): Book
  return {
    accounts = {},
    servers = {},
    keys = {},
    choices = {
      isOn = true,
      policy = "leave",
      fallback = "",
      rewritesHttps = true,
      signsCommits = true,
      signsTags = true,
      recordsUses = true,
    },
  }
end

-- A line of a file, whatever was typed or stored.
local function line(raw: any): string
  local text = if type(raw) == "string" then string.gsub(raw, "%c", " ") else ""

  return string.match(text, "^%s*(.-)%s*$") or ""
end

local function list(raw: any): { any }
  return if type(raw) == "table" then raw else {}
end

local function port(raw: any): number?
  local number = tonumber(raw)

  return if number and number % 1 == 0 and number >= 1 and number <= MOST_PORT then number else nil
end

local function places(raw: any): { address.Address }
  local found: { address.Address } = {}

  for _, item in list(raw) do
    local place = list(item) :: any
    local user, number = line(place.user), port(place.port)
    local authority = `{if user == "" then "git" else user}@{line(place.host)}{if number then `:{number}` else ""}`
    local parsed = address.parse(`ssh://{authority}/{line(place.path)}`)

    if parsed then
      table.insert(found, parsed)
    end
  end

  return found
end

local function account(raw: any, position: number): Account?
  local saved = list(raw) :: any
  local id, color, glyph = line(saved.id), line(saved.color), line(saved.glyph)
  local isColor = table.find(COLORS, color) ~= nil or string.find(color, COLOR) ~= nil

  if not string.find(id, "^[%w%-]+$") then
    return nil
  end

  return {
    id = id,
    name = line(saved.name),
    author = line(saved.author),
    mail = line(saved.mail),
    key = line(saved.key),
    signs = line(saved.signs),
    places = places(saved.places),
    color = if isColor then color else COLORS[(position - 1) % #COLORS + 1],
    glyph = if string.find(glyph, GLYPH) then glyph else "",
    letters = line(saved.letters),
  }
end

local function server(raw: any): Server?
  local saved = list(raw) :: any
  local id, hosts = line(saved.id), {} :: { string }

  for _, host in list(saved.hosts) do
    if type(host) == "string" and string.find(host, PATTERN) then
      table.insert(hosts, host)
    end
  end

  if not string.find(id, "^[%w%-]+$") or #hosts == 0 then
    return nil
  end

  local user, jump = line(saved.user), line(saved.jump)

  return {
    id = id,
    hosts = hosts,
    user = if string.find(user, USER) then user else "",
    port = port(saved.port),
    key = line(saved.key),
    jump = if string.find(jump, JUMP) then jump else "",
    forwards = saved.forwards == true,
  }
end

-- The type and the blob become a line of a file, so nothing else gets into them.
local function key(raw: any): Key?
  local saved = list(raw) :: any
  local kind, blob = line(saved.kind), line(saved.blob)

  if string.find(kind, "^[%w@%.%-]+$") and string.find(blob, "^[%w+/=]+$") then
    return { kind = kind, blob = blob, name = line(saved.name) }
  end

  return nil
end

local function choices(raw: any): Choices
  local saved, found = list(raw) :: any, M.empty().choices :: any

  for name, default in found do
    if type(saved[name]) == type(default) then
      found[name] = saved[name]
    end
  end

  if found.policy ~= "block" and found.policy ~= "account" then
    found.policy = "leave"
  end

  return found
end

-- Only what can be used of a file that anyone may have edited.
function M.normalize(raw: any): Book
  local saved, book = list(raw) :: any, M.empty()

  for i, item in list(saved.accounts) do
    table.insert(book.accounts, account(item, i) :: any)
  end

  for _, item in list(saved.servers) do
    table.insert(book.servers, server(item) :: any)
  end

  for _, item in list(saved.keys) do
    table.insert(book.keys, key(item) :: any)
  end

  book.choices = choices(saved.choices)

  return book
end

function M.find(items: { any }, id: string?): any
  for _, item in items do
    if item.id == id then
      return item
    end
  end

  return nil
end

function M.keyOf(book: Book, blob: string): Key?
  for _, one in book.keys do
    if one.blob == blob then
      return one
    end
  end

  return nil
end

-- The key that signs, or nil.
function M.signer(one: Account): string?
  if one.signs == NONE or one.signs == "" then
    return nil
  end

  return if one.signs == SAME then one.key else one.signs
end

-- From a name, and unlike the others. It is part of names of files and of hosts.
function M.newId(items: { any }, name: string): string
  local base = string.gsub(string.gsub(string.lower(name), "[^a-z0-9]+", "-"), "^%-+", "")
  base = string.sub(string.gsub(base, "%-+$", ""), 1, 24)
  base = if base == "" then "item" else base
  local id, count = base, 1

  while M.find(items, id) do
    count += 1
    id = `{base}-{count}`
  end

  return id
end

function M.accountProblem(one: Account): Problem?
  if one.name == "" then
    return "name"
  elseif one.author == "" or not string.find(one.author, "[^%s%.,:;<>\"\\']") then
    return "author"
  elseif not string.find(one.mail, "^[^%s<>@]+@[^%s<>@]+$") then
    return "mail"
  end

  return if one.key == "" then "key" elseif #one.places == 0 then "places" else nil
end

function M.hosts(words: string): { string }?
  local hosts: { string } = {}

  for word in string.gmatch(words, "[^%s,]+") do
    if not string.find(word, PATTERN) then
      return nil
    end

    table.insert(hosts, word)
  end

  return if #hosts > 0 then hosts else nil
end

-- `portWords` is what was typed, since a record only holds a port that is one.
function M.serverProblem(one: Server, portWords: string): Problem?
  if #one.hosts == 0 then
    return "hosts"
  elseif one.user ~= "" and not string.find(one.user, USER) then
    return "user"
  elseif portWords ~= "" and port(portWords) == nil then
    return "port"
  elseif one.jump ~= "" and not string.find(one.jump, JUMP) then
    return "jump"
  end

  return if one.key == "" then "key" else nil
end

-- git compares with the letters as they are, so a rule has its path in two ways: as it was written, and in small letters.
local function covers(place: address.Address, found: address.Address): boolean
  if place.host ~= found.host or place.port ~= found.port then
    return false
  elseif place.path == "" then
    return true
  end

  for _, path in { place.path, string.lower(place.path) } do
    if found.path == path or string.sub(found.path, 1, #path + 1) == `{path}/` then
      return true
    end
  end

  return false
end

-- The account with the longest rule for it. Of two alike, the first one.
function M.accountFor(book: Book, found: address.Address): (Account?, address.Address?)
  local best: Account?, rule: address.Address? = nil, nil

  for _, one in book.accounts do
    for _, place in one.places do
      if covers(place, found) and (rule == nil or #place.path > #rule.path) then
        best, rule = one, place
      end
    end
  end

  return best, rule
end

-- A rule that only the size of the letters keeps from counting.
function M.almost(book: Book, found: address.Address): address.Address?
  for _, one in book.accounts do
    for _, place in one.places do
      local small = table.clone(place)
      small.path = string.lower(place.path)

      if covers(small, { host = found.host, path = string.lower(found.path), user = "", port = found.port }) then
        return place
      end
    end
  end

  return nil
end

-- As ssh reads `*` and `?`.
function M.matches(pattern: string, host: string): boolean
  local escaped = string.gsub(string.lower(pattern), "[%.%-]", "%%%0")
  escaped = string.gsub(string.gsub(escaped, "%*", ".*"), "%?", ".")

  return string.find(string.lower(host), `^{escaped}$`) ~= nil
end

local function accepts(one: Server, host: string): boolean
  local isFound = false

  for _, pattern in one.hosts do
    local denied = string.match(pattern, "^!(.+)$")

    if denied and M.matches(denied, host) then
      return false
    end

    isFound = isFound or denied == nil and M.matches(pattern, host)
  end

  return isFound
end

-- The names come before the patterns, and a long one before a short one: ssh takes the first that fits.
function M.sortedServers(book: Book): { Server }
  local sorted = table.clone(book.servers)

  local function weight(one: Server): number
    local least = math.huge

    for _, pattern in one.hosts do
      least = math.min(least, #pattern + (if string.find(pattern, "[%*%?]") then 0 else 1000))
    end

    return least
  end

  table.sort(sorted, function(a: Server, b: Server): boolean
    local first, second = weight(a), weight(b)

    return if first == second then a.id < b.id else first > second
  end)

  return sorted
end

function M.serverFor(book: Book, host: string): Server?
  for _, one in M.sortedServers(book) do
    if accepts(one, host) then
      return one
    end
  end

  return nil
end

return table.freeze(M)
