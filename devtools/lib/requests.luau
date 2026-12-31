--!strict
-- A request of the HTTP client, and the book the panel keeps them in.

export type Request = {
  id: string,
  folder: string,
  name: string,
  method: string,
  url: string,
  headers: string, -- one "Name: value" per line
  body: string,
  target: string, -- the browser to look like; "" for plain curl
  session: string, -- the profile whose cookies to send; "" for none
  proxy: string,
}
export type Environment = { name: string, values: string } -- one "name=value" per line
export type Book = {
  requests: { Request },
  environments: { Environment },
  environment: string, -- the name of the one in use; "" for none
  draft: Request, -- what is being edited, with the id of the one it came from
}

local METHODS = { "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS" }
local SAFE: { [string]: boolean? } = { GET = true, HEAD = true, OPTIONS = true }
local VARIABLE = "{{%s*([%w_%-%.]+)%s*}}"

local M = { METHODS = table.freeze(METHODS) }

function M.new(): Request
  return {
    id = "",
    folder = "",
    name = "",
    method = "GET",
    url = "",
    headers = "",
    body = "",
    target = "",
    session = "",
    proxy = "",
  }
end

-- Keeps what is right in a request from a file, since anyone can edit it.
local function restored(value: any): Request
  local request = M.new()

  if type(value) ~= "table" then
    return request
  end

  for field in request :: any do
    if type(value[field]) == "string" then
      (request :: any)[field] = value[field]
    end
  end

  return request
end

function M.book(value: any): Book
  local source: any = if type(value) == "table" then value else {}
  local book: Book = { requests = {}, environments = {}, environment = "", draft = restored(source.draft) }

  for _, request in if type(source.requests) == "table" then source.requests else {} do
    table.insert(book.requests, restored(request))
  end

  for _, environment in if type(source.environments) == "table" then source.environments else {} do
    if type(environment) == "table" and type(environment.name) == "string" then
      table.insert(book.environments, { name = environment.name, values = tostring(environment.values or "") })
    end
  end

  book.environment = if type(source.environment) == "string" then source.environment else ""

  return book
end

local function nextId(book: Book): string
  local highest = 0

  for _, request in book.requests do
    highest = math.max(highest, tonumber(request.id) or 0)
  end

  return tostring(highest + 1)
end

-- Adds a request, or replaces the one with its id. Returns the id.
function M.save(book: Book, request: Request): string
  local saved = table.clone(request)

  for i, known in book.requests do
    if known.id == saved.id then
      book.requests[i] = saved
      return saved.id
    end
  end

  saved.id = nextId(book)
  table.insert(book.requests, saved)

  return saved.id
end

function M.remove(book: Book, id: string)
  for i, request in book.requests do
    if request.id == id then
      table.remove(book.requests, i)
      break
    end
  end
end

function M.find(book: Book, id: string): Request?
  for _, request in book.requests do
    if request.id == id then
      return request
    end
  end

  return nil
end

-- By the alphabet, with those outside a folder first.
function M.folders(book: Book): { { name: string, requests: { Request } } }
  local byName: { [string]: { Request } } = {}
  local names: { string } = {}

  for _, request in book.requests do
    if byName[request.folder] == nil then
      byName[request.folder] = {}
      table.insert(names, request.folder)
    end

    table.insert(byName[request.folder], request)
  end

  table.sort(names)
  local folders: { { name: string, requests: { Request } } } = {}

  for i, name in names do
    folders[i] = { name = name, requests = byName[name] }
  end

  return folders
end

function M.variables(book: Book): { [string]: string }
  local values: { [string]: string } = {}

  for _, environment in book.environments do
    if environment.name == book.environment then
      for name, value in string.gmatch(environment.values, "([%w_%-%.]+)[ \t]*=[ \t]*([^\n]*)") do
        values[name] = value
      end
    end
  end

  return values
end

-- The request with the values in place of `{{name}}`, and the names that have none.
function M.filled(request: Request, values: { [string]: string }): (Request, { string })
  local filled = table.clone(request)
  local missing: { string } = {}

  local function fill(text: string): string
    return (
      string.gsub(text, VARIABLE, function(name)
        if values[name] == nil and not table.find(missing, name) then
          table.insert(missing, name)
        end

        return values[name]
      end)
    )
  end

  filled.url, filled.headers = noctalia.string.trim(fill(request.url)), fill(request.headers)
  filled.body, filled.proxy = fill(request.body), fill(request.proxy)

  if filled.url ~= "" and not string.find(filled.url, "^%a[%w+.-]*://") then
    filled.url = `https://{filled.url}`
  end

  return filled, missing
end

export type Header = { name: string, value: string }

function M.headers(text: string): { Header }
  local list: { Header } = {}

  for line in string.gmatch(text, "[^\r\n]+") do
    local name, value = string.match(line, "^%s*([^:%s]+)%s*:%s*(.-)%s*$")

    if name and value then
      table.insert(list, { name = name, value = value })
    end
  end

  return list
end

-- Headers, and the type of a JSON body when none of them says it.
function M.sentHeaders(request: Request): { Header }
  local list = M.headers(request.headers)

  if not string.find(request.body, "^%s*[{%[]") then
    return list
  end

  for _, header in list do
    if string.lower(header.name) == "content-type" then
      return list
    end
  end

  table.insert(list, { name = "content-type", value = "application/json" })

  return list
end

-- Whether sending it again and again changes nothing on the other side.
function M.isSafe(request: Request): boolean
  return SAFE[request.method] == true
end

return table.freeze(M)
