--!strict
-- Asks GitHub who the names of the addresses are, and gets the pictures of the accounts. What it said is kept for a week.

local client = require("../lib/client.luau")
local flow = require("../shared/flow.luau")
local log = require("../lib/log.luau")
local profiles = require("../lib/profiles.luau")
local session = require("./session.luau")
local storage = require("../shared/storage.luau")

local FILE, FOLDER = "profiles.json", "photos"
local API = "https://api.github.com/users/"
local RETRY_MS = 600000 -- after a try that failed

local isAsking, isAgain = false, false
local failedAt = -math.huge

local M = {}

local function now(): number
  return noctalia.nowMs() // 1000
end

local function path(name: string): string?
  local paths = session.paths()

  return if paths then `{paths.folder}/{FOLDER}/{name}` else nil
end

function M.load()
  local found = profiles.normalize(storage.read(FILE))

  for name, profile in found do
    local file = path(name)

    if profile and file and noctalia.fileExists(file) then
      profile.photo = file
    end
  end

  session.state.profiles = found
end

local function ask(name: string): profiles.Profile?
  local response: HttpResponse = flow.await(function(onDone)
    local request: HttpRequest = {
      url = `{API}{name}`,
      headers = { "Accept: application/vnd.github+json", "User-Agent: noctalia-plugin" },
    }

    if not noctalia.http(request, onDone) then
      onDone({ ok = false, status = 0, body = "" })
    end
  end)

  return if response.ok then profiles.parse(response.status, noctalia.json.decode(response.body), now()) else nil
end

-- False when GitHub does not answer: the others would not get one either.
local function learn(name: string): boolean
  local known = session.state.profiles[name]

  if not profiles.isOld(known, now()) then
    return true
  end

  local found = ask(name)

  if found then
    found.photo = if known then known.photo else nil
    session.state.profiles[name] = found
  end

  return found ~= nil
end

local function fetch(name: string)
  local profile, file = session.state.profiles[name], path(name)

  if profile == nil or file == nil then
    return
  end

  local info = if noctalia.fileExists(file) then noctalia.fileInfo(file) else nil
  profile.photo = if info then file else nil

  -- A picture is as old as its profile.
  if profile.picture == "" or (info and info.mtime >= profile.at) then
    return
  end

  local temporary = `{file}.tmp`
  local isHere: boolean = flow.await(function(onDone)
    if not noctalia.download(profiles.pictureUrl(profile), temporary, onDone) then
      onDone(false)
    end
  end)

  if isHere and noctalia.renameFile(temporary, file) then
    profile.photo = file
  end
end

local function follow(): boolean
  local state = session.state
  local folder = path("")

  if folder then
    noctalia.mkdirAll(folder)
  end

  for _, one in state.book.accounts do
    for _, place in one.places do
      local name = profiles.nameOf(place)

      if name and not learn(name) then
        return false
      end
    end
  end

  for _, one in state.book.accounts do
    local login = profiles.loginOf(one, state.profiles, client.greeted(state, one.id))

    if login and noctalia.getConfig("show_photos") ~= false then
      if not learn(login) then
        return false
      end

      fetch(login)
    end
  end

  return true
end

function M.follow()
  isAgain = isAsking -- for what changed in the meantime

  if isAsking or noctalia.nowMs() - failedAt < RETRY_MS then
    return
  end

  isAsking = true

  flow.run(function()
    if not follow() then
      failedAt = noctalia.nowMs()
      log.warn("GitHub did not say who the names are")
    end

    isAsking = false
    storage.write(FILE, session.state.profiles)
    session.publish()

    if isAgain then
      M.follow()
    end
  end)
end

return table.freeze(M)
