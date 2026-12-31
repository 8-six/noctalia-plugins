--!strict
-- What a panel remembers between two drawings, and the files it reads when the service says there is something new.

local client = require("../lib/client.luau")
local compare = require("./compare.luau")
local containers = require("./containers.luau")
local converter = require("./converter.luau")
local cookies = require("./cookies.luau")
local detail = require("./detail.luau")
local files = require("../lib/files.luau")
local find = require("./find.luau")
local pretty = require("../lib/pretty.luau")
local requests = require("../lib/requests.luau")
local rules = require("../lib/rules.luau")
local sessions = require("../lib/session.luau")
local storage = require("../shared/storage.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local MOST_BODY = 4000000 -- what the host reads at once

local M = {}

function M.new(): views.State
  return {
    page = "capture",
    section = "requests",
    group = "all",
    typed = "",
    part = "body",
    isCopying = false,
    wanted = "",
    place = 1,
    showsSame = false,
    rules = {},
    isCapturing = noctalia.getConfig("capture_browsers") ~= false,
    cookies = {},
    isNew = false,
    book = requests.book(nil),
    tab = "answer",
    lines = {},
    received = {},
    isCut = false,
    isNaming = false,
    isImporting = false,
    isEditingEnvironment = false,
    isMeasuring = false,
    times = 20,
    together = 4,
    revision = 0,
    path = "",
    converter = converter.new(),
    host = "",
    containerGroup = "all",
    containerFilter = "",
    log = {},
    proxies = {},
    proxyUsers = {},
    isEnding = false,
  }
end

local function read(name: string, onContent: (string) -> ())
  local path = files.path(name)

  if path then
    noctalia.readFileAsync(path, function(content)
      onContent(content or "")
    end)
  end
end

local function readDetail(state: views.State, draw: () -> ())
  read(files.DETAIL, function(content)
    local found = detail.read(noctalia.json.decode(content))

    -- Another click may have come in between.
    if found and found.number == state.number then
      state.detail = found
      draw()
    end
  end)
end

-- Each answer on the way, from the first redirect to the last one.
local function headerLines(content: string): { pretty.Line }
  local headers: { views.Header } = {}

  for line in string.gmatch(content, "[^\r\n]+") do
    local name, value = string.match(line, "^([^:%s]+):%s*(.*)$")
    table.insert(headers, if name and value then { name, value } else { line, "" })
  end

  return detail.headerLines(headers)
end

local function readAnswer(state: views.State, own: sessions.Answer, draw: () -> ())
  read(files.HEADERS, function(content)
    state.received = headerLines(content)
    draw()
  end)

  if own.size > MOST_BODY then
    state.lines = { { indent = 0, text = noctalia.tr("detail.large", { size = text.size(own.size) }), kind = "mark" } }
    return
  end

  read(files.BODY, function(content)
    if string.find(string.sub(content, 1, 1000), "%z") then
      local words = noctalia.tr("detail.binary", { size = text.size(#content) })
      state.lines, state.isCut = { { indent = 0, text = words, kind = "mark" } }, false
    else
      state.lines, state.isCut = pretty.lines(content)
    end

    draw()
  end)
end

local function readFound(state: views.State, draw: () -> ())
  read(files.FOUND, function(content)
    state.found, state.place = find.read(noctalia.json.decode(content)), 1
    local first = if state.found then state.found.places[1] else nil

    if first then
      state.number = first.number
      client.send("detail", first.number)
    end

    draw()
  end)
end

local function readCompared(state: views.State, draw: () -> ())
  read(files.COMPARED, function(content)
    state.sides = compare.read(noctalia.json.decode(content))
    draw()
  end)
end

local function readLog(state: views.State, draw: () -> ())
  read(files.LOG, function(content)
    state.log = containers.lines(content)
    draw()
  end)
end

local detailAt, answerAt, foundAt, comparedAt, logAt = 0, 0, 0, 0, 0

local function followCapture(state: views.State, session: sessions.Session, draw: () -> ())
  local shown = session.detail

  if shown == nil then
    state.detail = nil
  elseif shown.t ~= detailAt then
    detailAt = shown.t
    readDetail(state, draw)
  end

  local found, compared = session.found, session.compared

  if found == nil then
    state.found = nil
  elseif not found.isLooking and found.t ~= foundAt then
    foundAt = found.t
    readFound(state, draw)
  end

  if compared == nil then
    state.sides = nil
  elseif not compared.isGone and compared.t ~= comparedAt then
    comparedAt = compared.t
    readCompared(state, draw)
  end
end

-- Reads what is newer than what is shown.
function M.follow(state: views.State, draw: () -> ())
  local session = client.session()
  local own, log = session.sending.answer, session.log
  followCapture(state, session, draw)

  if log and log.id == state.container and log.t ~= logAt then
    logAt = log.t
    readLog(state, draw)
  end

  if own and own.t ~= answerAt then
    answerAt = own.t
    readAnswer(state, own, draw)
  end
end

-- After the panel opened: the files may be of the last time.
function M.forget()
  detailAt, answerAt, comparedAt = 0, 0, 0
end

function M.readRules(state: views.State)
  state.rules = rules.list(storage.read(files.RULES))
end

function M.readCookies(state: views.State)
  local id = state.cookiesOf
  state.cookies = if id then cookies.read(storage.read(files.cookies(id))) else {}
end

return table.freeze(M)
