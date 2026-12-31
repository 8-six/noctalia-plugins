--!strict
-- What to change in the requests that pass through the capture. bridge/rules.py applies it.

export type Kind = "block" | "header" | "file" | "status" | "delay" | "dns"
export type Rule = {
  id: string,
  kind: Kind,
  match: string, -- hosts, paths or addresses with `*`, between commas
  value: string,
  isOn: boolean,
}
export type Mistake = "match" | "header" | "file" | "status" | "delay" | "dns"

local MOST_DELAY = 60000

local M = { KINDS = table.freeze({ "block", "header", "file", "status", "delay", "dns" } :: { Kind }) }

local function isWithin(value: string, low: number, high: number): boolean
  local number = if string.find(value, "^%d+$") then tonumber(value) else nil

  return number ~= nil and number >= low and number <= high
end

local CHECKS: { [Kind]: (value: string) -> boolean } = {
  block = function()
    return true
  end,
  header = function(value)
    return string.find(value, "^[%w%-_]+%s*:") ~= nil
  end,
  file = function(value)
    return string.find(value, "^~?/.") ~= nil
  end,
  status = function(value)
    return isWithin(value, 200, 599)
  end,
  delay = function(value)
    return isWithin(value, 1, MOST_DELAY)
  end,
  dns = function(value)
    return string.find(value, "^[%w%.%-:]+$") ~= nil
  end,
}

function M.new(kind: Kind, match: string): Rule
  return { id = "", kind = kind, match = match, value = "", isOn = true }
end

function M.mistake(rule: Rule): Mistake?
  if noctalia.string.trim(rule.match) == "" then
    return "match"
  elseif not CHECKS[rule.kind](rule.value) then
    return rule.kind :: any
  end

  return nil
end

-- From the file, which anyone can edit. What is wrong is left out.
function M.list(value: any): { Rule }
  local list: { Rule } = {}

  for _, found in if type(value) == "table" then value :: { any } else {} do
    if type(found) == "table" and CHECKS[found.kind] then
      local rule: Rule = {
        id = tostring(found.id or #list + 1),
        kind = found.kind,
        match = tostring(found.match or ""),
        value = tostring(found.value or ""),
        isOn = found.isOn == true,
      }

      if M.mistake(rule) == nil then
        table.insert(list, rule)
      end
    end
  end

  return list
end

-- Adds a rule, or replaces the one with its id.
function M.save(list: { Rule }, rule: Rule)
  local saved = table.clone(rule)
  saved.match, saved.value = noctalia.string.trim(rule.match), noctalia.string.trim(rule.value)
  local highest = 0

  for i, known in list do
    if known.id == saved.id then
      list[i] = saved
      return
    end

    highest = math.max(highest, tonumber(known.id) or 0)
  end

  saved.id = tostring(highest + 1)
  table.insert(list, saved)
end

function M.remove(list: { Rule }, id: string)
  for i, rule in list do
    if rule.id == id then
      table.remove(list, i)
      return
    end
  end
end

function M.countOn(list: { Rule }): number
  local count = 0

  for _, rule in list do
    if rule.isOn then
      count += 1
    end
  end

  return count
end

return table.freeze(M)
