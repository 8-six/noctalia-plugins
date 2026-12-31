--!strict
-- The requests that were captured: the list the service keeps, and the part of it that a panel shows.

export type Flow = {
  number: string,
  profile: string,
  method: string,
  scheme: string,
  host: string,
  path: string,
  status: number?, -- nil while there is no answer
  kind: string,
  size: number?,
  startedAt: number, -- ms
  duration: number?, -- ms
  problem: string?,
}
export type Group = "all" | "api" | "pages" | "errors"
export type Bar = { left: number, width: number } -- from 0 to 1

local MOST = 400
local FIRST_ERROR = 400
local LEAST_SPAN, LEAST_BAR = 200, 0.01
local API: { [string]: boolean? } = { json = true, xml = true, stream = true, ws = true, text = true }

local M = { GROUPS = table.freeze({ "all", "api", "pages", "errors" } :: { Group }) }

-- Puts the news into `list`, which stays in the order of the numbers.
function M.merge(list: { Flow }, news: { Flow })
  for _, flow in news do
    local position = #list + 1

    for i = #list, 1, -1 do
      if list[i].number == flow.number then
        position = i
        break
      end
    end

    list[position] = flow
  end

  local extra = #list - MOST

  if extra > 0 then
    table.move(list, extra + 1, #list, 1)

    for i = #list, MOST + 1, -1 do
      list[i] = nil
    end
  end
end

function M.hasFailed(flow: Flow): boolean
  return flow.problem ~= nil or (flow.status or 0) >= FIRST_ERROR
end

local function isIn(flow: Flow, group: Group): boolean
  if group == "api" then
    return API[flow.kind] == true or flow.method == "POST"
  elseif group == "pages" then
    return flow.kind == "html"
  elseif group == "errors" then
    return M.hasFailed(flow)
  end

  return true
end

-- Every word has to be somewhere in the request: "shop 404" finds the errors of a shop.
local function hasWords(flow: Flow, words: { string }): boolean
  local text = string.lower(`{flow.method} {flow.status or ""} {flow.host}{flow.path} {flow.kind}`)

  for _, word in words do
    if not string.find(text, word, 1, true) then
      return false
    end
  end

  return true
end

-- The newest `most` that match, the oldest first, and how many match in all. Without a profile, of all of them.
function M.matching(list: { Flow }, group: Group, typed: string, profile: string?, most: number): ({ Flow }, number)
  local words: { string } = {}

  for word in string.gmatch(string.lower(typed), "%S+") do
    table.insert(words, word)
  end

  local found: { Flow } = {}

  for _, flow in list do
    if (profile == nil or flow.profile == profile) and isIn(flow, group) and hasWords(flow, words) then
      table.insert(found, flow)
    end
  end

  return table.move(found, math.max(1, #found - most + 1), #found, 1, {}), #found
end

function M.errors(list: { Flow }): number
  local count = 0

  for _, flow in list do
    if M.hasFailed(flow) then
      count += 1
    end
  end

  return count
end

-- Where each request stands between the first and the last one shown.
function M.waterfall(shown: { Flow }): { Bar }
  local first, last = math.huge, 0

  for _, flow in shown do
    first = math.min(first, flow.startedAt)
    last = math.max(last, flow.startedAt + (flow.duration or 0))
  end

  local span = math.max(LEAST_SPAN, last - first)
  local bars: { Bar } = {}

  for i, flow in shown do
    local left = math.min((flow.startedAt - first) / span, 1 - LEAST_BAR)
    bars[i] = { left = left, width = math.clamp((flow.duration or 0) / span, LEAST_BAR, 1 - left) }
  end

  return bars
end

return table.freeze(M)
