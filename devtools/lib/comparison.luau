--!strict
-- What is different between two requests, such as the one of a browser and the one of a script.

export type Header = { string } -- its name and its value
export type Side = {
  url: string,
  status: number?,
  version: string, -- of HTTP
  ja4: string?, -- how the client said hello, or nil without TLS
  headers: { Header },
  size: number, -- of the answer
}
export type Row = { key: string, isHeader: boolean, left: string, right: string, isSame: boolean }

local NONE = "" -- of a side that has no such thing
local BEFORE = 12 -- letters shown before the first that differs

local M = {}

-- By the lower-case name. A cookie is told by its names: the values are long, and different all the time.
local function valuesOf(side: Side): ({ [string]: string }, { string })
  local values: { [string]: string } = {}
  local names: { string } = {}

  for _, header in side.headers do
    local name, value = string.lower(header[1]), header[2]

    if name == "cookie" then
      value = string.gsub(string.gsub(value, "=[^;]*", ""), ";%s*", ", ")
    end

    if values[name] == nil then
      table.insert(names, name)
      values[name] = value
    else
      values[name] ..= `, {value}`
    end
  end

  return values, names
end

function M.rows(left: Side, right: Side): { Row }
  local rows: { Row } = {}

  local function add(key: string, isHeader: boolean, one: string?, other: string?)
    table.insert(
      rows,
      { key = key, isHeader = isHeader, left = one or NONE, right = other or NONE, isSame = one == other }
    )
  end

  local leftValues, leftNames = valuesOf(left)
  local rightValues, rightNames = valuesOf(right)
  add(
    "status",
    false,
    if left.status then tostring(left.status) else nil,
    if right.status then tostring(right.status) else nil
  )
  add("ja4", false, left.ja4, right.ja4)
  add("version", false, left.version, right.version)
  add("url", false, left.url, right.url)
  add("order", false, table.concat(leftNames, ", "), table.concat(rightNames, ", "))

  for _, name in leftNames do
    add(name, true, leftValues[name], rightValues[name])
  end

  for _, name in rightNames do
    if leftValues[name] == nil then
      add(name, true, nil, rightValues[name])
    end
  end

  add("size", false, tostring(left.size), tostring(right.size))

  return rows
end

-- Two long values from a little before the first difference, for where only `most` letters fit.
function M.near(left: string, right: string, most: number): (string, string)
  local start = 1

  while start <= #left and string.byte(left, start) == string.byte(right, start) do
    start += 1
  end

  start -= BEFORE

  if start <= 1 or math.max(#left, #right) <= most then
    return left, right
  end

  -- Not in the middle of a letter.
  while (string.byte(left, start) or 0) // 64 == 2 do
    start -= 1
  end

  return `…{string.sub(left, start)}`, `…{string.sub(right, start)}`
end

return table.freeze(M)
