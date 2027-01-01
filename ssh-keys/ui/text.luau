--!strict
-- The words for what the service publishes.

local address = require("../lib/address.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")
local profiles = require("../lib/profiles.luau")
local uses = require("../lib/uses.luau")

local MINUTE, HOUR, DAY = 60, 3600, 86400
local MOST_LETTERS = 2

local M = {}

-- "PE" for Personal, "EN" for Estúdio Norte.
function M.letters(one: book.Account): string
  if one.letters ~= "" then
    return one.letters
  end

  local letters: { string } = {}
  local words: { string } = {}

  for word in string.gmatch(one.name, "%S+") do
    table.insert(words, word)
  end

  for _, word in if #words > 1 then words else { words[1] or "?" } do
    for _, code in utf8.codes(word) do
      table.insert(letters, utf8.char(code))

      if #words > 1 or #letters == MOST_LETTERS then
        break
      end
    end
  end

  return string.upper(table.concat(letters, "", 1, math.min(#letters, MOST_LETTERS)))
end

function M.age(at: number): string
  local seconds = math.max(0, noctalia.nowMs() // 1000 - at)

  if seconds < MINUTE then
    return noctalia.tr("time.now")
  elseif seconds < HOUR then
    return noctalia.tr("time.minutes", { count = seconds // MINUTE })
  elseif seconds < DAY then
    return noctalia.tr("time.hours", { count = seconds // HOUR })
  end

  return noctalia.trp("time.days", seconds // DAY)
end

local function day(at: number): string
  return noctalia.formatTime("%Y-%m-%d", at)
end

-- The heading of a day in the history.
function M.day(at: number): string
  local now = noctalia.nowMs() // 1000

  if day(at) == day(now) then
    return noctalia.tr("time.today")
  elseif day(at) == day(now - DAY) then
    return noctalia.tr("time.yesterday")
  end

  return noctalia.formatTime(noctalia.dateFormat(), at)
end

function M.clock(at: number): string
  return noctalia.formatTime(noctalia.timeFormat(), at)
end

function M.what(use: uses.Use): string
  return noctalia.tr(`use.{use.what}`)
end

function M.keyName(shown: book.Book, blob: string): string
  local key = book.keyOf(shown, blob)

  if key == nil then
    return noctalia.tr("key.missing")
  end

  return if key.name == "" then key.kind else key.name
end

-- The key behind a use.
function M.usedKey(shown: book.Book, use: uses.Use): string
  if use.kind == "none" then
    return noctalia.tr("use.no_rule")
  end

  local one: book.Account? = book.find(shown.accounts, use.id)

  if one == nil then
    return ""
  end

  local isSigned = use.what == "commit" or use.what == "tag"

  return M.keyName(shown, if isSigned then book.signer(one) or one.key else one.key)
end

-- "host", "user", "organization", "owner" while nobody said which of the two, "repository" or "group".
function M.kindOf(known: profiles.Profiles, place: address.Address): string
  local depth = address.depth(place)

  if depth ~= 1 then
    return if depth == 0 then "host" elseif depth == 2 then "repository" else "group"
  end

  local name = profiles.nameOf(place)
  local profile = if name then known[name] else nil

  return if profile and profile.kind ~= "none" then profile.kind else "owner"
end

-- What is wrong with 1Password or with the files, in a few words, or nil.
function M.trouble(state: client.State): string?
  if state.problem then
    return noctalia.tr("trouble.file")
  elseif state.git ~= "ok" then
    return noctalia.tr(`trouble.git_{state.git}`)
  elseif state.agent == "off" or state.agent == "missing" or state.agent == "empty" then
    return noctalia.tr(`trouble.{state.agent}`)
  end

  return nil
end

return table.freeze(M)
