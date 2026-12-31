--!strict
-- The Flatpak apps with an update, from the JSON of `flatpak remote-ls --updates`.

local problem = require("./problem.luau")

-- `icon` is a path, "" when there is none and nil before the service has looked.
export type Application = { ref: string, id: string, name: string, size: string, icon: string? }

export type Apps = {
  list: { Application },
  isChecking: boolean,
  hasChecked: boolean,
  checkProblem: problem.Problem?,
  updating: { string }?, -- refs
  problem: problem.Problem?, -- of the last update
  failed: { string }, -- ids of the apps that it names
}

local UNITS: { [string]: number } = { bytes = 1, kb = 1e3, mb = 1e6, gb = 1e9 }

local M = { ALL = "all" } -- in the place of a ref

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
  return apps.problem ~= nil and #apps.list > 0
end

-- The sizes added up, in the units Flatpak writes. nil when one of them cannot be read.
function M.total(list: { Application }): string?
  local bytes = 0

  for _, app in list do
    local amount, unit = string.match(app.size, "^([%d.]+)%s*(%a+)$")
    local scale = if unit then UNITS[string.lower(unit)] else nil

    if amount == nil or scale == nil then
      return nil
    end

    bytes += (tonumber(amount) or 0) * scale
  end

  return if bytes >= UNITS.gb
    then string.format("%.1f GB", bytes / UNITS.gb)
    else string.format("%.1f MB", bytes / UNITS.mb)
end

-- The list without what has just been updated, until the next check confirms it.
function M.without(list: { Application }, refs: { string }): { Application }
  local rest: { Application } = {}

  for _, app in list do
    if not table.find(refs, app.ref) then
      table.insert(rest, app)
    end
  end

  return rest
end

-- The apps that an update could not bring up to date, by id.
function M.failed(output: string): { string }
  local ids: { string } = {}

  for id in string.gmatch(output, "Failed to update ([%w%._%-]+)") do
    if not table.find(ids, id) then
      table.insert(ids, id)
    end
  end

  return ids
end

-- The refs that are in the list, in its order, so that nothing else can be updated.
function M.known(list: { Application }, refs: { string }): { string }
  local known: { string } = {}

  for _, app in list do
    if table.find(refs, app.ref) or table.find(refs, M.ALL) then
      table.insert(known, app.ref)
    end
  end

  return known
end

return table.freeze(M)
