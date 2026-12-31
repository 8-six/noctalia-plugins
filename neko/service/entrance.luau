--!strict
-- Takes the user of this computer into the room without asking for the password. Neko gives a token for the password,
-- and its page takes one from the address. Other users could read an address among the arguments of `xdg-open`, so the
-- browser gets a file that leads there, in the folder that is closed to them, and only for a moment.

local clock = require("../shared/clock.luau")
local commands = require("./commands.luau")
local files = require("../lib/files.luau")
local flow = require("../shared/flow.luau")
local log = require("../lib/log.luau")
local room = require("../lib/room.luau")

local FILE = "enter.html"
local KEEP_MS = 30000 -- a browser may have to start first
local TOKEN = "^[%w%-_%.]+$"
local PAGE = [[<!doctype html><meta charset="utf-8"><title>Neko</title><script>location.replace("%s")</script>]]
local SNAPS = "/var/lib/snapd/desktop/applications" -- a browser from there reads no hidden folder

local token: string? = nil -- of the room that is open

local M = {}

local function ask(request: HttpRequest): HttpResponse
  return flow.await(function(onDone)
    if not noctalia.http(request, onDone) then
      onDone({ ok = false, status = 0, body = "" })
    end
  end)
end

-- The same token as before keeps the user the same person in the room.
local function isKnown(base: string): boolean
  if token == nil then
    return false
  end

  local response = ask({ url = `{base}/api/whoami`, headers = { `Authorization: Bearer {token}` } })

  return response.ok and response.status == 200
end

local function login(base: string): string?
  local passwords = files.passwords()

  if passwords == nil then
    return nil
  end

  local response = ask({
    url = `{base}/api/login`,
    method = "POST",
    headers = { "Content-Type: application/json" },
    body = noctalia.json.encode({ username = noctalia.tr("host"), password = passwords.admin }),
  })
  local answer = if response.ok and response.status == 200 then noctalia.json.decode(response.body) else nil
  local given = if type(answer) == "table" then answer.token else nil

  return if type(given) == "string" and string.find(given, TOKEN) then given else nil
end

local function handler(kind: string): string
  return noctalia.string.trim(commands.run({ "xdg-mime", "query", "default", kind }).stdout)
end

-- A file has to open in the browser too, and not in an editor.
local function canOpenFile(): boolean
  local browser = handler("x-scheme-handler/http")

  return browser ~= "" and handler("text/html") == browser and not noctalia.fileExists(`{SNAPS}/{browser}`)
end

local function pathOf(): string?
  local folder = files.folder()

  return if folder then `{folder}/{FILE}` else nil
end

-- What a shell that ended too soon left there.
function M.clean()
  local path = pathOf()

  if path and noctalia.fileExists(path) then
    noctalia.removeFile(path)
  end
end

local function writePage(url: string): string?
  local path = pathOf()

  if path == nil or not noctalia.writeFile(path, string.format(PAGE, url)) then
    return nil
  end

  clock.after(KEEP_MS, M.clean)

  return path
end

-- From a coroutine. Without a token the page asks for the name and the password.
function M.enter(record: room.Record)
  local base = `http://127.0.0.1:{record.httpPort}`
  local target = room.localUrl(record)

  if canOpenFile() then
    if not isKnown(base) then
      token = login(base)
    end

    local path = if token then writePage(`{target}/?token={token}`) else nil

    if path then
      target = path
    else
      log.warn("the room gave no token")
    end
  end

  noctalia.runAsync({ "xdg-open", target })
end

return table.freeze(M)
