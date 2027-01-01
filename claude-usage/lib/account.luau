--!strict
-- What the service publishes about each account, and which of them is meant.

local limits = require("./limits.luau")
local usage = require("./usage.luau")

-- "unknown" has nobody to ask, and "none" has no plan: a key of the API, or no login.
export type Answer = "unknown" | "ok" | "none" | "old" | "failed"

export type Account = {
  id: string, -- its folder
  name: string,
  plan: string?, -- "pro", "max", "team", "enterprise"
  answer: Answer,
  limits: limits.Limits?, -- the last that were read, also after a failure
  usage: usage.Usage,
}

export type State = {
  accounts: { Account },
  at: number?, -- seconds, of the last time that everything was read
  isBusy: boolean,
  isMissing: boolean, -- no program to ask
}

local M = {}

-- Where Claude Code answered last. The first one while nobody knows.
function M.inUse(accounts: { Account }): Account?
  local found = accounts[1]

  for _, one in accounts do
    if (one.usage.last or "") > (found.usage.last or "") then
      found = one
    end
  end

  return found
end

-- What a bar widget is about: "in_use", "all", or the one with that name.
function M.chosen(accounts: { Account }, which: string, name: string): { Account }
  if which == "all" then
    return accounts
  end

  for _, one in if which == "one" then accounts else {} do
    if string.lower(one.name) == string.lower(name) then
      return { one }
    end
  end

  return { M.inUse(accounts) :: Account? } :: { Account }
end

return table.freeze(M)
