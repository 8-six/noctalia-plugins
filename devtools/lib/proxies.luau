--!strict
-- The proxies that were saved, the ways in which lists of them are written, and what a try of one tells.

local browsers = require("./browsers.luau")

export type Proxy = { id: string, name: string, address: string }
export type Mistake = "name" | "address"
export type Problem = "password" | "refused" | "timeout" | "other"
-- `exit` is where a request comes out. The rest of it needs Python.
export type Result = {
  isTrying: boolean,
  ms: number?,
  exit: string?,
  country: string?,
  owner: string?,
  problem: Problem?,
  line: string?, -- of curl, for "other"
}

local LOGIN_ASKED = "407"
local TIMED_OUT, REFUSED = "28", "7"

local M = {}

-- The address in a line, which may start with a name for it. nil when there is none.
local function addressOf(word: string): string?
  if browsers.proxy(word) then
    return word
  end

  -- What sellers of proxies give: "host:port:user:password".
  local scheme, rest = string.match(word, "^(%a%w*://)(.+)$")
  local place, login = string.match(rest or word, "^([%w%.%-_]+:%d+):([^:]+:.+)$")
  local address = if place then `{scheme or ""}{login}@{place}` else ""

  return if browsers.proxy(address) then address else nil
end

function M.read(line: string): Proxy?
  local words = noctalia.string.trim(line)
  local name, rest = string.match(words, "^([^%s,;]+)[%s,;]+(%S+)$")
  local address = addressOf(rest or words)

  return if address then { id = "", name = name or "", address = address } else nil
end

function M.mistake(proxy: Proxy): Mistake?
  if noctalia.string.trim(proxy.name) == "" then
    return "name"
  end

  return if addressOf(noctalia.string.trim(proxy.address)) then nil else "address"
end

-- From the file, which anyone can edit. What is wrong is left out.
function M.list(value: any): { Proxy }
  local list: { Proxy } = {}

  for _, found in if type(value) == "table" then value :: { any } else {} do
    if type(found) == "table" and string.find(tostring(found.id), "^%d+$") then
      local proxy: Proxy = { id = found.id, name = tostring(found.name or ""), address = tostring(found.address or "") }

      if M.mistake(proxy) == nil then
        table.insert(list, proxy)
      end
    end
  end

  return list
end

function M.find(list: { Proxy }, id: string?): Proxy?
  for _, proxy in list do
    if proxy.id == id then
      return proxy
    end
  end

  return nil
end

-- Adds a proxy, or replaces the one with its id. Returns the id.
function M.save(list: { Proxy }, proxy: Proxy): string
  local address = noctalia.string.trim(proxy.address)
  local saved: Proxy =
    { id = proxy.id, name = noctalia.string.trim(proxy.name), address = addressOf(address) or address }
  local highest = 0

  for i, known in list do
    if known.id == saved.id then
      list[i] = saved
      return saved.id
    end

    highest = math.max(highest, tonumber(known.id) or 0)
  end

  saved.id = tostring(highest + 1)
  table.insert(list, saved)

  return saved.id
end

function M.remove(list: { Proxy }, id: string)
  for i, proxy in list do
    if proxy.id == id then
      table.remove(list, i)
      return
    end
  end
end

local function has(list: { Proxy }, address: string): boolean
  for _, proxy in list do
    if proxy.address == address then
      return true
    end
  end

  return false
end

-- Adds one per line. Returns how many are new, and how many lines have no address.
function M.paste(list: { Proxy }, pasted: string): (number, number)
  local added, wrong = 0, 0

  for line in string.gmatch(pasted, "[^\r\n]+") do
    local proxy = M.read(line)

    if proxy == nil then
      wrong += if string.find(line, "%S") then 1 else 0
    elseif not has(list, proxy.address) then
      proxy.name = if proxy.name == "" then browsers.proxyName(proxy.address) else proxy.name
      M.save(list, proxy)
      added += 1
    end
  end

  return added, wrong
end

-- From what curl writes: "id status status-of-the-proxy seconds exit-code message". `body` is what the service answered.
function M.result(line: string, body: string): (string?, Result)
  local id, status, asked, seconds, code, message = string.match(line, "^(%d+) (%d+) (%d+) ([%d%.]+) (%d+) ?(.*)$")
  local result: Result = { isTrying = false }

  if id == nil then
    return nil, result
  elseif status == LOGIN_ASKED or asked == LOGIN_ASKED then
    result.problem = "password"
  elseif code == TIMED_OUT then
    result.problem = "timeout"
  elseif code == REFUSED then
    result.problem = "refused"
  elseif code ~= "0" or status ~= "200" then
    result.problem, result.line = "other", if message == "" then `HTTP {status}` else message
  else
    result.ms = math.round((tonumber(seconds) or 0) * 1000)
    result.exit = string.match(body, "^%s*([%x%.:]+)%s*$")
  end

  return id, result
end

return table.freeze(M)
