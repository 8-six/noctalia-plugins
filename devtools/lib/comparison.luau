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

local NONE = "–"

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

return table.freeze(M)
