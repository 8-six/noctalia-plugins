--!strict
-- The Flatpak apps with an update, from the JSON of `flatpak remote-ls --updates`.

-- `icon` is a path, "" when there is none and nil before the service has looked.
export type Application = { ref: string, id: string, name: string, size: string, icon: string? }

export type Apps = {
  list: { Application },
  isChecking: boolean,
  hasChecked: boolean,
  hasCheckFailed: boolean,
  updating: string?, -- a ref, or ALL
  hasUpdateFailed: boolean,
}

local M = { ALL = "all" }

local function application(entry: any): Application?
  if type(entry) ~= "table" or type(entry.ref) ~= "string" or type(entry.application_id) ~= "string" then
    return nil
  end

  local name = if type(entry.name) == "string" and entry.name ~= "" then entry.name else entry.application_id

  return { ref = entry.ref, id = entry.application_id, name = name, size = tostring(entry.download_size or "") }
end

-- Sorted by name. An app installed both for the user and for the system is there once, since one
-- command updates the two.
function M.updates(entries: any): { Application }
  local list: { Application } = {}
  local isKnown: { [string]: boolean? } = {}

  if type(entries) ~= "table" then
    return list
  end

  for _, entry in entries do
    local found = application(entry)

    if found and not isKnown[found.ref] then
      isKnown[found.ref] = true
      table.insert(list, found)
    end
  end

  table.sort(list, function(left, right)
    return string.lower(left.name) < string.lower(right.name)
  end)

  return list
end

-- A failure is over when nothing is left to update.
function M.hasFailed(apps: Apps): boolean
  return apps.hasUpdateFailed and #apps.list > 0
end

-- The list without what has just been updated, until the next check confirms it.
function M.without(list: { Application }, target: string): { Application }
  local rest: { Application } = {}

  for _, app in list do
    if target ~= M.ALL and app.ref ~= target then
      table.insert(rest, app)
    end
  end

  return rest
end

function M.has(list: { Application }, ref: string): boolean
  for _, app in list do
    if app.ref == ref then
      return true
    end
  end

  return false
end

return table.freeze(M)
