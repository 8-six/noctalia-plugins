--!strict
-- What the service publishes, and how an entry asks it for a change.

local answer = require("./answer.luau")
local book = require("./book.luau")
local keys = require("./keys.luau")
local mirror = require("../shared/mirror.luau")
local profiles = require("./profiles.luau")
local uses = require("./uses.luau")

-- "empty" is an agent that answers and has no key for us.
export type Agent = "starting" | "on" | "empty" | "off" | "missing"

-- The last try to log in on one host.
export type Test = {
  key: string,
  id: string, -- of the account
  host: string, -- to show
  target: string, -- for ssh
  state: "waiting" | "running" | answer.Kind,
  login: string?,
  at: number, -- seconds
}

-- A file of the user that could not be read or written.
export type Problem = { file: string, line: string }

-- A file of the user with a line of ours, or without it.
export type Link = { path: string, isLinked: boolean }

-- "old" does not know the conditions that the rules are made of, and skips them without a word.
export type Git = "ok" | "old" | "missing"

export type State = {
  git: Git,
  book: book.Book,
  agent: Agent,
  visible: { string }, -- the blobs that the agent has now
  uses: { uses.Use },
  tests: { Test },
  profiles: profiles.Profiles,
  problem: Problem?,
  links: { Link },
  author: string, -- what the user's own configuration of git says
  mail: string,
}

export type Op =
  "save_account" -- a book.Account
  | "remove_account" -- an id
  | "choose" -- { name, value } of book.Choices
  | "test" -- the id of an account
  | "trust" -- the key of a test whose host is new: in a terminal
  | "open_app"
  | "clear_uses"
  | "refresh"

export type Command = { op: Op, value: any, t: number }

local M = {}

-- nil until the service has published for the first time.
function M.state(): State?
  return mirror.get(keys.STATE)
end

function M.send(op: Op, value: any)
  local command: Command = { op = op, value = value, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

function M.testsOf(state: State, id: string): { Test }
  local found: { Test } = {}

  for _, test in state.tests do
    if test.id == id then
      table.insert(found, test)
    end
  end

  return found
end

-- As GitHub greeted the key of an account.
function M.greeted(state: State, id: string): string?
  for _, test in M.testsOf(state, id) do
    if test.host == "github.com" and test.login then
      return test.login
    end
  end

  return nil
end

function M.isTesting(tests: { Test }): boolean
  for _, test in tests do
    if test.state == "waiting" or test.state == "running" then
      return true
    end
  end

  return false
end

-- The file with the picture of an account, unless it has a look of its own.
function M.photo(state: State, one: book.Account): string?
  local login = profiles.loginOf(one, state.profiles, M.greeted(state, one.id))
  local profile = if login then state.profiles[login] else nil

  return if profile and not one.hidesPhoto then profile.photo else nil
end

-- Whether an account is for what belongs to this name on the site.
local function owns(shown: book.Book, test: Test): boolean
  local one: book.Account? = book.find(shown.accounts, test.id)

  for _, place in if one then one.places else {} do
    if string.lower(place.path) == string.lower(test.login or "") then
      return true
    end
  end

  return false
end

-- Another account that the same site knows by the same name: one of the two has the key of the other. The one that has
-- a rule for that name is right.
function M.twin(state: State, test: Test): Test?
  if test.login == nil or owns(state.book, test) then
    return nil
  end

  for _, other in state.tests do
    if other.id ~= test.id and other.host == test.host and other.login == test.login then
      return other
    end
  end

  return nil
end

return table.freeze(M)
