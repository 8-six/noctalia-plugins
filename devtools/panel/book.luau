--!strict
-- What the page of the HTTP client does with its book: saves, imports, and hands a request to the service.

local client = require("../lib/client.luau")
local files = require("../lib/files.luau")
local imports = require("../lib/imports.luau")
local requests = require("../lib/requests.luau")
local storage = require("../shared/storage.luau")
local views = require("./view.luau")

local MOST_IMPORT, MOST_REQUESTS = 1500000, 300 -- what one callback can read in its time

local M = {}

function M.load(state: views.State)
  state.book = requests.book(storage.read(files.BOOK))
  state.revision += 1
end

function M.keep(state: views.State)
  storage.write(files.BOOK, state.book)
end

-- With a note when a variable has no value.
function M.filled(state: views.State): requests.Request
  local filled, missing = requests.filled(state.book.draft, requests.variables(state.book))
  state.note = if #missing > 0 then noctalia.tr("client.missing", { names = table.concat(missing, ", ") }) else nil

  return filled
end

function M.send(state: views.State, times: number, together: number)
  local request = M.filled(state)
  state.confirming = nil
  M.keep(state)

  if state.note then
    return
  elseif times == 1 then
    state.tab = "answer"
  end

  storage.write(files.SENDING, { request = request, times = times, together = together })
  client.send("send")
end

-- Finds what the request needs. The answer shows as long as this request does.
function M.trim(state: views.State)
  local request = M.filled(state)
  state.confirming = nil
  M.keep(state)

  if state.note or not requests.isSafe(request) then
    return
  end

  state.tab, state.trimmed = "headers", { t = noctalia.nowMs(), revision = state.revision }
  storage.write(files.SENDING, { request = request, times = 1, together = 1 })
  client.send("trim")
end

function M.open(state: views.State, request: requests.Request)
  state.book.draft = table.clone(request)
  state.revision += 1
  state.note, state.confirming = nil, nil
  M.keep(state)
end

function M.save(state: views.State)
  local draft = state.book.draft

  if draft.name == "" then
    draft.name = string.match(draft.url, "^[^/]*//[^/]+([^?]*)") or draft.url
  end

  draft.id = requests.save(state.book, draft)
  state.isNaming = false
  M.keep(state)
end

function M.remove(state: views.State, id: string)
  requests.remove(state.book, id)

  if state.book.draft.id == id then
    state.book.draft.id = "" -- it can be saved again
  end

  M.keep(state)
end

local function addAll(state: views.State, found: imports.Found)
  for i = 1, math.min(#found.requests, MOST_REQUESTS) do
    requests.save(state.book, found.requests[i])
  end

  local folder = if found.requests[1] then found.requests[1].folder else ""

  if found.base then
    table.insert(state.book.environments, { name = folder, values = `base={found.base}` })
    state.book.environment = folder
  end

  state.isImporting = false
  state.note = noctalia.trp("client.imported", math.min(#found.requests, MOST_REQUESTS))
  M.keep(state)
end

-- From the clipboard or from a file: a curl command, a HAR or an OpenAPI document.
function M.import(state: views.State, content: string)
  if #content > MOST_IMPORT then
    state.note = noctalia.tr("client.too_large")
    return
  end

  local command = imports.curl(noctalia.string.trim(content))

  if command then
    M.open(state, command)
    state.isImporting, state.tab = false, "headers"
    return
  end

  local found = imports.document(noctalia.json.decode(content))

  if found and #found.requests > 0 then
    addAll(state, found)
  else
    state.note = noctalia.tr("client.unknown")
  end
end

return table.freeze(M)
