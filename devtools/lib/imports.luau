--!strict
-- Requests from elsewhere: a curl command, a HAR file, or an OpenAPI document in JSON.

local requests = require("./requests.luau")
local words = require("./words.luau")

export type Found = { requests: { requests.Request }, base: string? } -- `base` is the address of an OpenAPI document

type Reader = (request: requests.Request, value: string) -> ()

local OPENAPI_METHODS = { "get", "post", "put", "patch", "delete", "head", "options" }
-- What the client or curl works out by itself. A copied one would be wrong for another body.
local LEFT_OUT: { [string]: boolean? } = { ["content-length"] = true, host = true, connection = true }

local M = {}

local function addHeader(request: requests.Request, line: string)
  request.headers = if request.headers == "" then line else `{request.headers}\n{line}`
end

local function addBody(request: requests.Request, text: string)
  request.body = if request.body == "" then text else `{request.body}&{text}`

  if request.method == "GET" then
    request.method = "POST"
  end
end

local function named(name: string): Reader
  return function(request, value)
    addHeader(request, `{name}: {value}`)
  end
end

local function setMethod(request: requests.Request, value: string)
  request.method = string.upper(value)
end

local function setProxy(request: requests.Request, value: string)
  request.proxy = value
end

local function setJson(request: requests.Request, value: string)
  addBody(request, value)
  addHeader(request, "content-type: application/json")
end

local OPTIONS: { [string]: Reader? } = {
  ["-H"] = addHeader,
  ["--header"] = addHeader,
  ["-X"] = setMethod,
  ["--request"] = setMethod,
  ["-d"] = addBody,
  ["--data"] = addBody,
  ["--data-raw"] = addBody,
  ["--data-binary"] = addBody,
  ["--data-ascii"] = addBody,
  ["--json"] = setJson,
  ["-b"] = named("cookie"),
  ["--cookie"] = named("cookie"),
  ["-A"] = named("user-agent"),
  ["--user-agent"] = named("user-agent"),
  ["-e"] = named("referer"),
  ["--referer"] = named("referer"),
  ["-x"] = setProxy,
  ["--proxy"] = setProxy,
  ["--url"] = function(request, value)
    request.url = value
  end,
}

-- Options with a value that a request does not have.
local IGNORED: { [string]: boolean? } = {
  ["-o"] = true,
  ["--output"] = true,
  ["-w"] = true,
  ["--write-out"] = true,
  ["-m"] = true,
  ["--max-time"] = true,
  ["--connect-timeout"] = true,
  ["--retry"] = true,
  ["-u"] = true,
  ["--user"] = true,
  ["--resolve"] = true,
  ["-F"] = true,
  ["--form"] = true,
}

-- Reads one word of a command. Returns whether the next one was its value.
local function read(request: requests.Request, word: string, after: string?): boolean
  local reader = OPTIONS[word]

  if reader and after then
    reader(request, after)
    return true
  elseif IGNORED[word] then
    return true
  elseif word == "-I" or word == "--head" then
    request.method = "HEAD"
    return false
  elseif string.sub(word, 1, 1) ~= "-" then
    request.url = word
    return false
  end

  -- A short option may touch its value: `-XPOST`.
  local touching = OPTIONS[string.sub(word, 1, 2)]

  if touching and #word > 2 and string.sub(word, 2, 2) ~= "-" then
    touching(request, string.sub(word, 3))
  end

  return false
end

-- nil when the text is not a curl command with an address.
function M.curl(text: string): requests.Request?
  local list = words.split(text)

  if not string.find(list[1] or "", "curl") then
    return nil
  end

  local request = requests.new()
  local position = 2

  while position <= #list do
    local tookNext = read(request, list[position], list[position + 1])
    position += if tookNext then 2 else 1
  end

  return if request.url == "" then nil else request
end

local function lines(headers: any): string
  local list: { string } = {}

  for _, header in if type(headers) == "table" then headers :: { any } else {} do
    local name = tostring(header.name)

    if not LEFT_OUT[string.lower(name)] and string.sub(name, 1, 1) ~= ":" then
      table.insert(list, `{name}: {header.value}`)
    end
  end

  return table.concat(list, "\n")
end

local function har(entries: { any }): Found
  local found: Found = { requests = {} }

  for _, entry in entries do
    local source = if type(entry) == "table" then entry.request else nil

    if type(source) == "table" and type(source.url) == "string" then
      local request = requests.new()
      request.method, request.url = tostring(source.method), source.url
      request.folder, request.name = "HAR", string.match(source.url, "^%a+://[^/]+([^?]*)") or source.url
      request.headers = lines(source.headers)
      request.body = if type(source.postData) == "table" then tostring(source.postData.text or "") else ""
      table.insert(found.requests, request)
    end
  end

  return found
end

local function openapi(document: any): Found
  local servers: any = document.servers
  local first = if type(servers) == "table" then servers[1] else nil
  local found: Found = { requests = {}, base = if type(first) == "table" then tostring(first.url) else "" }
  local title = if type(document.info) == "table" then tostring(document.info.title) else "OpenAPI"
  local paths: { string } = {}

  for path in document.paths do
    table.insert(paths, path)
  end

  table.sort(paths)

  for _, path in paths do
    for _, method in OPENAPI_METHODS do
      local operation = document.paths[path][method]

      if type(operation) == "table" then
        local request = requests.new()
        request.method, request.folder = string.upper(method), title
        request.name = operation.summary or operation.operationId or path
        request.url = "{{base}}" .. string.gsub(path, "{([^}]+)}", "{{%1}}")
        table.insert(found.requests, request)
      end
    end
  end

  return found
end

-- What a decoded JSON document is, or nil when it is neither.
function M.document(document: any): Found?
  if type(document) ~= "table" then
    return nil
  elseif type(document.log) == "table" and type(document.log.entries) == "table" then
    return har(document.log.entries)
  elseif type(document.paths) == "table" then
    return openapi(document)
  end

  return nil
end

return table.freeze(M)
