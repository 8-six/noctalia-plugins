--!strict
-- What an update of the system changes, from the list that `abroot upgrade --check-only` prints, as
-- lib/shell.luau passes it on: a package has its name, the version before and the one after, with tabs between.

export type Kind = "upgraded" | "added" | "removed" | "downgraded"
export type Change = { kind: Kind, name: string, before: string, after: string }

local KINDS: { [string]: Kind? } =
  { Added = "added", Upgraded = "upgraded", Downgraded = "downgraded", Removed = "removed" }

local M = { KINDS = table.freeze({ "upgraded", "added", "removed", "downgraded" }) :: { Kind } }

function M.of(lines: { string }): { Change }
  local list: { Change } = {}
  local kind: Kind? = nil

  for _, line in lines do
    local words = string.split(line, "\t")

    if kind and #words == 3 then
      table.insert(list, { kind = kind, name = words[1], before = words[2], after = words[3] })
    elseif string.sub(line, -1) == ":" then
      kind = KINDS[string.sub(line, 1, -2)]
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
