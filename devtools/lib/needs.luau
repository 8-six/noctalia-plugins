--!strict
-- Finds which headers and cookies a request needs, by sending it without them.

local requests = require("./requests.luau")

export type Unit = string -- "header accept", "cookie sid", or "session" for the cookies of the profile
export type Sample = { status: number, size: number, kind: string }

local LIMITED = 429

local M = {}

local function cookiesOf(value: string): { { name: string, text: string } }
  local list = {}

  for text in string.gmatch(value, "[^;%s][^;]*") do
    table.insert(list, { name = string.match(text, "^([^=]*)") or text, text = text })
  end

  return list
end

function M.units(request: requests.Request): { Unit }
  local units: { Unit } = {}

  for _, header in requests.headers(request.headers) do
    if string.lower(header.name) == "cookie" then
      for _, cookie in cookiesOf(header.value) do
        table.insert(units, `cookie {cookie.name}`)
      end
    else
      table.insert(units, `header {string.lower(header.name)}`)
    end
  end

  if request.session ~= "" then
    table.insert(units, "session")
  end

  return units
end

function M.without(request: requests.Request, removed: { Unit }): requests.Request
  local own = table.clone(request)
  local lines: { string } = {}

  for _, header in requests.headers(request.headers) do
    if string.lower(header.name) == "cookie" then
      local kept: { string } = {}

      for _, cookie in cookiesOf(header.value) do
        if not table.find(removed, `cookie {cookie.name}`) then
          table.insert(kept, cookie.text)
        end
      end

      if #kept > 0 then
        table.insert(lines, `{header.name}: {table.concat(kept, "; ")}`)
      end
    elseif not table.find(removed, `header {string.lower(header.name)}`) then
      table.insert(lines, `{header.name}: {header.value}`)
    end
  end

  own.headers = table.concat(lines, "\n")
  own.session = if table.find(removed, "session") then "" else request.session

  return own
end

-- The same answer, as far as one can tell without knowing the site: its status, its type, and about its size.
function M.isAlike(one: Sample, other: Sample): boolean
  return one.status == other.status
    and one.kind == other.kind
    and other.size >= one.size / 2
    and other.size <= one.size * 2
end

-- What can go. `try` sends the request. nil when the site began to refuse because of how many came.
function M.find(request: requests.Request, try: (requests.Request) -> Sample): { Unit }?
  local units = M.units(request)
  local first = try(request)

  if #units == 0 or first.status == LIMITED then
    return if #units == 0 then {} else nil
  end

  if M.isAlike(first, try(M.without(request, units))) then
    return units
  end

  local removed: { Unit } = {}

  for _, unit in units do
    table.insert(removed, unit)
    local sample = try(M.without(request, removed))

    if sample.status == LIMITED then
      return nil
    elseif not M.isAlike(first, sample) then
      table.remove(removed)
    end
  end

  return removed
end

return table.freeze(M)
