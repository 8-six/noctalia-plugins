--!strict
-- The accounts and the choices of the user, and which of them an address belongs to.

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
  hidesPhoto: boolean, -- the one of the profile on GitHub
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
export type Book = { accounts: { Account }, keys: { Key }, choices: Choices }
export type Problem = "name" | "author" | "mail" | "key" | "places"

local SAME, NONE = "same", "none"
local COLORS = { "secondary", "primary", "tertiary" }
local COLOR, GLYPH = "^#%x%x%x%x%x%x$", "^[%w%-]+$"
local MOST_PORT = 65535

local M = { SAME = SAME, NONE = NONE, COLORS = COLORS }

function M.empty(): Book
  return {
    accounts = {},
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
    hidesPhoto = saved.hidesPhoto == true,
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

local function byName(a: { name: string }, b: { name: string }): boolean
  return string.lower(a.name) < string.lower(b.name)
end

-- Everything that the panel lists, from A to Z.
function M.sort(book: Book)
  table.sort(book.accounts, byName :: any)
  table.sort(book.keys, byName :: any)

  for _, one in book.accounts do
    table.sort(one.places, function(a: address.Address, b: address.Address): boolean
      return string.lower(address.text(a)) < string.lower(address.text(b))
    end)
  end
end

-- Only what can be used of a file that anyone may have edited.
function M.normalize(raw: any): Book
  local saved, book = list(raw) :: any, M.empty()

  for i, item in list(saved.accounts) do
    table.insert(book.accounts, account(item, i) :: any)
  end

  for _, item in list(saved.keys) do
    table.insert(book.keys, key(item) :: any)
  end

  book.choices = choices(saved.choices)
  M.sort(book)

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

return table.freeze(M)
