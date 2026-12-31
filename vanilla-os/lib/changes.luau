--!strict
-- What an update of the system changes, from the list that `abroot upgrade --check-only` prints.

export type Kind = "upgraded" | "added" | "removed" | "downgraded"
export type Change = { kind: Kind, name: string, before: string, after: string }

local KINDS: { [string]: Kind? } =
  { Added = "added", Upgraded = "upgraded", Downgraded = "downgraded", Removed = "removed" }
local ENTRY = "(%S+)%s+'([^']*)' %-> '([^']*)'"

local M = { KINDS = table.freeze({ "upgraded", "added", "removed", "downgraded" }) :: { Kind } }

function M.of(lines: { string }): { Change }
  local list: { Change } = {}
  local kind: Kind? = nil

  for _, line in lines do
    local heading = string.match(line, "^(%a+):$")
    local name, before, after = string.match(line, ENTRY)

    if heading then
      kind = KINDS[heading]
    elseif kind and name and before and after then
      table.insert(list, { kind = kind, name = name, before = before, after = after })
    end
  end

  return list
end

function M.ofKind(list: { Change }, kind: Kind): { Change }
  local found: { Change } = {}

  for _, change in list do
    if change.kind == kind then
      table.insert(found, change)
    end
  end

  return found
end

return table.freeze(M)
