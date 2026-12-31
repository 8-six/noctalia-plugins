--!strict
-- Turns a text into another, one step after the other, and tells what a text is.

local digest = require("./digest.luau")
local encoding = require("./encoding.luau")
local facts = require("./facts.luau")
local imports = require("./imports.luau")
local snippets = require("./snippets.luau")

export type Kind =
  "json"
  | "jwt"
  | "curl"
  | "link"
  | "address"
  | "color"
  | "time"
  | "cron"
  | "hash"
  | "percent"
  | "html"
  | "base64"
  | "text"
export type StepId =
  "from_base64"
  | "to_base64"
  | "from_percent"
  | "to_percent"
  | "from_hex"
  | "to_hex"
  | "from_html"
  | "to_html"
  | "pretty"
  | "compact"
  | "pick"
  | "jwt"
  | "link"
  | "time"
  | "cron"
  | "address"
  | "color"
  | "python"
  | "go"
  | "md5"
  | "sha1"
  | "sha256"
export type Step = { id: StepId, value: string } -- `value` is the way that "pick" follows

local INDENT = "  "
local CLOSING: { [string]: string? } = { ["{"] = "}", ["["] = "]" }
local SMALL = 512 -- what is longer is no link, time or address
local MOST_GUESSES = 6
local HASHES: { [number]: boolean? } = { [32] = true, [40] = true, [56] = true, [64] = true, [96] = true, [128] = true }

-- In the order in which they are offered.
local STEPS: { StepId } = {
  "from_base64",
  "to_base64",
  "from_percent",
  "to_percent",
  "from_hex",
  "to_hex",
  "from_html",
  "to_html",
  "pretty",
  "compact",
  "pick",
  "jwt",
  "link",
  "time",
  "cron",
  "address",
  "color",
  "python",
  "go",
  "md5",
  "sha1",
  "sha256",
}

local M = { STEPS = table.freeze(STEPS) }

-- What belongs together: a string, a mark, or a word. Spaces between them are left out. nil when it is not JSON.
local function tokens(text: string): { string }?
  if not string.find(text, "^%s*[{%[]") then
    return nil
  end

  local list: { string } = {}
  local position = string.find(text, "%S")

  while position do
    local letter = string.sub(text, position, position)
    local token = letter

    if letter == '"' then
      local ending = position

      repeat
        ending = string.find(text, '["\\]', ending + 1) :: any
        local isEscape = ending ~= nil and string.sub(text, ending, ending) == "\\"
        ending = if isEscape then ending + 1 else ending
      until not isEscape

      if ending == nil then
        return nil
      end

      token = string.sub(text, position, ending)
    elseif not string.find(letter, "[%[%]{}:,]") then
      token = string.match(text, "^[%w%.%+%-]+", position) or ""
    end

    if token == "" then
      return nil
    end

    table.insert(list, token)
    position = string.find(text, "%S", position + #token)
  end

  return list
end

local function breakTo(depth: number): string
  return "\n" .. string.rep(INDENT, depth)
end

-- It keeps the order of the names and the numbers as they are written, which decoding would not.
local function pretty(text: string): string?
  local list = tokens(text)

  if list == nil then
    return nil
  end

  local parts: { string } = {}
  local depth = 0

  for i, token in list do
    local before, after = CLOSING[list[i - 1] or ""], CLOSING[token]

    if after then
      depth += 1
      table.insert(parts, token)
    end

    if token == "}" or token == "]" then
      depth = math.max(0, depth - 1)
      table.insert(parts, if before then token else breakTo(depth) .. token)
    elseif token == "," then
      table.insert(parts, token .. breakTo(depth))
    elseif after == nil then
      table.insert(parts, if token == ":" then ": " else token)
    elseif list[i + 1] ~= after then
      table.insert(parts, breakTo(depth))
    end
  end

  return table.concat(parts)
end

local function compact(text: string): string?
  local list = tokens(text)

  return if list then table.concat(list) else nil
end

local function told(list: { facts.Fact }?): string?
  if list == nil then
    return nil
  end

  local lines: { string } = {}

  for i, fact in list do
    local name = if fact.isLiteral then fact.name else noctalia.tr(`converter.fact.{fact.name}`)
    lines[i] = if fact.name then `{name}: {fact.value}` else fact.value
  end

  return table.concat(lines, "\n")
end

-- The two parts that can be read, and the time at which it ends.
local function jwt(text: string): string?
  local head, body = string.match(text, "^([%w_-]+)%.([%w_-]+)%.[%w_-]*$")
  local header = if head then encoding.fromBase64(head) else nil
  local payload = if body then encoding.fromBase64(body) else nil

  if header == nil or payload == nil or not string.find(header, '^%s*{.*"alg"') then
    return nil
  end

  local ends = string.match(payload, '"exp"%s*:%s*(%d+)')
  local note = if ends then `, "expires": "{os.date("!%Y-%m-%dT%H:%M:%SZ", tonumber(ends))}"` else ""

  return pretty(`\{"header": {header}, "payload": {payload}{note}}`)
end

local function code(text: string, language: snippets.Language): string?
  local request = imports.curl(text)

  return if request then snippets.of(language, request) else nil
end

type Way = { name: string?, index: number?, isEach: boolean? }

local function wayOf(path: string): { Way }?
  local ways: { Way } = {}
  local rest = string.gsub(path, "^%$", "")

  while rest ~= "" do
    local name, afterName = string.match(rest, "^%.?([%w_%-]+)(.*)$")
    local index, afterIndex = string.match(rest, "^%.?%[(%d*)%](.*)$")
    local quoted, afterQuoted = string.match(rest, '^%.?%["([^"]*)"%](.*)$')

    if index then
      table.insert(ways, if index == "" then { isEach = true } else { index = tonumber(index) })
    elseif name or quoted then
      table.insert(ways, { name = quoted or name })
    elseif rest ~= "." then
      return nil
    end

    rest = afterIndex or afterQuoted or afterName or ""
  end

  return ways
end

local function follow(value: any, ways: { Way }, position: number): any
  local way = ways[position]

  if way == nil or type(value) ~= "table" then
    return if way == nil then value else nil
  elseif way.isEach then
    local list = {}

    for _, item in value do
      local found = follow(item, ways, position + 1)

      if found ~= nil then
        table.insert(list, found)
      end
    end

    return list
  end

  return follow(value[way.name or (way.index or 0) + 1], ways, position + 1)
end

local function pick(text: string, path: string): string?
  local value = noctalia.json.decode(text)
  local ways = wayOf(noctalia.string.trim(path))
  local found = if value ~= nil and ways then follow(value, ways, 1) else nil

  if found == nil then
    return nil
  end

  return if type(found) == "table" then pretty(noctalia.json.encode(found) or "") else tostring(found)
end

local function short(read: (string) -> { facts.Fact }?): (string) -> string?
  return function(text)
    return if #text <= SMALL then told(read(noctalia.string.trim(text))) else nil
  end
end

-- All but "pick", which needs its way too.
local ACTS: { [StepId]: ((text: string) -> string?)? } = {
  from_base64 = encoding.fromBase64,
  to_base64 = encoding.toBase64,
  from_percent = encoding.fromPercent,
  to_percent = encoding.toPercent,
  from_hex = encoding.fromHex,
  to_hex = encoding.toHex,
  from_html = encoding.fromHtml,
  to_html = encoding.toHtml,
  pretty = pretty,
  compact = compact,
  jwt = function(text)
    return jwt(noctalia.string.trim(text))
  end,
  link = function(text)
    return told(facts.link(noctalia.string.trim(text)))
  end,
  time = short(facts.time),
  cron = short(function(text)
    return facts.cron(text, noctalia.nowMs() // 1000)
  end),
  address = short(facts.address),
  color = short(facts.color),
  python = function(text)
    return code(text, "python")
  end,
  go = function(text)
    return code(text, "go")
  end,
  md5 = digest.md5,
  sha1 = digest.sha1,
  sha256 = digest.sha256,
}

local function act(step: Step, text: string): string?
  local own = ACTS[step.id]

  return if own then own(text) else pick(text, step.value)
end

local function shortKind(text: string): Kind?
  if #text > SMALL or string.find(text, "\n", 1, true) then
    return nil
  elseif facts.address(text) then
    return "address"
  elseif facts.color(text) then
    return "color"
  elseif facts.time(text) then
    return "time"
  elseif HASHES[#text] and not string.find(text, "%X") then
    return "hash"
  elseif facts.cron(text, noctalia.nowMs() // 1000) then
    return "cron"
  end

  return nil
end

function M.kind(content: string): Kind
  local text = noctalia.string.trim(content)

  if tokens(text) then
    return "json"
  elseif jwt(text) then
    return "jwt"
  elseif string.find(text, "^curl%s") then
    return "curl"
  elseif facts.link(text) then
    return "link"
  end

  local own = shortKind(text)

  if own then
    return own
  elseif encoding.fromPercent(text) and not string.find(text, "%s") then
    return "percent"
  elseif encoding.fromHtml(text) then
    return "html"
  end

  local inside = if #text >= 8 then encoding.fromBase64(text) else nil

  return if inside and encoding.isReadable(inside) then "base64" else "text"
end

local NEXT: { [Kind]: StepId? } = {
  json = "pretty",
  jwt = "jwt",
  curl = "python",
  link = "link",
  address = "address",
  color = "color",
  time = "time",
  cron = "cron",
  percent = "from_percent",
  html = "from_html",
  base64 = "from_base64",
}
-- After these there is another text to look at. The others end in something to read.
local OPENS: { [StepId]: boolean? } = { from_percent = true, from_html = true, from_base64 = true }

-- The steps that make a text readable.
function M.guess(content: string): { Step }
  local steps: { Step } = {}
  local text = content

  while #steps < MOST_GUESSES do
    local id = NEXT[M.kind(text)]
    local result = if id then act({ id = id, value = "" }, text) else nil

    if id == nil or result == nil then
      break
    end

    table.insert(steps, { id = id, value = "" })
    text = result

    if not OPENS[id] then
      break
    end
  end

  return steps
end

-- The text after the steps, and the position of the one that could not read what it got. The rest is left out then.
function M.run(content: string, steps: { Step }): (string, number?)
  local text = content

  for i, step in steps do
    local result = act(step, text)

    if result == nil then
      return text, i
    end

    text = result
  end

  return text, nil
end

-- Steps from a file, which anyone can edit.
function M.steps(value: any): { Step }
  local steps: { Step } = {}

  for _, step in if type(value) == "table" then value else {} do
    if type(step) == "table" and table.find(STEPS, step.id) then
      table.insert(steps, { id = step.id, value = if type(step.value) == "string" then step.value else "" })
    end
  end

  return steps
end

return table.freeze(M)
