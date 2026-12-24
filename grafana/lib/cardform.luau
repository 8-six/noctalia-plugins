--!strict
-- What is wrong with an unsaved card. A field that is not listed is fine.

local timerange = require("./timerange.luau")
local util = require("./util.luau")

export type Fields = {
  decimals: any, -- a number, "" when left out, or the text that is not a number
  min: any,
  max: any,
  from: string,
  to: string,
}
-- Names of messages under `edit.problem`.
export type Problems = { [string]: string }

local MAX_DECIMALS = 10

local M = {}

-- A number, "" for nothing, or the text itself while it is not a number.
function M.number(typed: string): any
  local trimmed = util.trim(typed)
  local value = tonumber((string.gsub(trimmed, ",", ".")))

  if value ~= nil and value == value and math.abs(value) < math.huge then
    return value
  end

  return trimmed
end

local function numberProblem(value: any): string?
  return if value == "" or type(value) == "number" then nil else "number"
end

local function decimalsProblem(value: any): string?
  if type(value) ~= "number" then
    return numberProblem(value)
  end

  return if value < 0 or value > MAX_DECIMALS or value % 1 ~= 0 then "decimals" else nil
end

local function isUnderMax(fields: Fields, low: number?, high: number?): boolean
  local min = if type(fields.min) == "number" then fields.min else low
  local max = if type(fields.max) == "number" then fields.max else high

  return min == nil or max == nil or min < max
end

local function momentProblem(value: string, isEnd: boolean, nowMs: number): string?
  return if timerange.parse(value, isEnd, nowMs) == nil then "moment" else nil
end

-- `low` and `high` are the limits Grafana gives, for a field left empty.
function M.problems(fields: Fields, low: number?, high: number?, nowMs: number): Problems
  local problems: Problems = {}
  problems.decimals = decimalsProblem(fields.decimals)
  problems.min, problems.max = numberProblem(fields.min), numberProblem(fields.max)
  problems.from, problems.to = momentProblem(fields.from, false, nowMs), momentProblem(fields.to, true, nowMs)

  if not (problems.min or problems.max or isUnderMax(fields, low, high)) then
    -- The one the user wrote is the one to correct.
    problems[if type(fields.max) == "number" then "max" else "min"] = "order"
  end

  if not (problems.from or problems.to or timerange.resolve(fields.from, fields.to, nowMs)) then
    problems.to = "before"
  end

  return problems
end

return table.freeze(M)
