--!strict
-- The last model of each card on disk, so a card shows something at once after a restart.

local apps = require("./app.luau")
local log = require("../lib/log.luau")
local models = require("../lib/model.luau")
local turns = require("../shared/turns.luau")
local util = require("../lib/util.luau")

type App = apps.App

type File = { path: string, size: number, mtime: number }

local BYTES_PER_MB = 1024 * 1024
local DEFAULT_LIMIT_MB = 32
local EXTENSION = ".json"

local M = {}

local function directory(): string?
  local dir = noctalia.pluginDataDir()
  return if dir then `{dir}/cache` else nil
end

-- Card ids come from config.json, which a person can edit: keep them inside the folder.
local function pathOf(id: string): string?
  local dir = directory()
  return if dir and string.match(id, "^[%w%-_]+$") then `{dir}/{id}{EXTENSION}` else nil
end

function M.write(app: App, id: string)
  local runtime = app.runtime[id]
  local dir, path = directory(), pathOf(id)

  if dir == nil or path == nil or runtime == nil or runtime.model == nil then
    return
  end

  local text = noctalia.json.encode({ fetchedAt = runtime.fetchedAt, model = runtime.model })

  if text == nil then
    return
  end

  noctalia.mkdirAll(dir)
  local ok, err = noctalia.writeFile(path, text)

  if not ok then
    log.warn(`could not write the cache: {err}`)
  end
end

local function remove(path: string)
  local ok, err = noctalia.removeFile(path)

  if not ok then
    log.warn(`could not remove a cache file: {err}`)
  end
end

function M.remove(id: string)
  local path = pathOf(id)

  if path and noctalia.fileExists(path) then
    remove(path)
  end
end

local function loadCard(app: App, id: string)
  local runtime = apps.runtimeOf(app, id)
  local path = pathOf(id)

  if path == nil or runtime.model or not noctalia.fileExists(path) then
    return
  end

  local text = noctalia.readFile(path)
  local cached = util.asTable(if text then noctalia.json.decode(text) else nil)

  if models.isCurrent(cached.model) then
    runtime.model, runtime.fetchedAt = cached.model, tonumber(cached.fetchedAt)
    runtime.isStale, runtime.status = true, "ok"
    apps.publishCard(app, id)
  end
end

-- Gives every card without data its cached model, marked as stale: one per turn, before the first query.
function M.load(app: App)
  for _, card in app.config.cards do
    turns.add(app.turns, function()
      loadCard(app, card.id)
    end)
  end
end

local function listKnown(app: App, dir: string): { File }
  local known: { [string]: boolean } = {}

  for _, card in app.config.cards do
    known[`{card.id}{EXTENSION}`] = true
  end

  local files: { File } = {}

  for _, name in noctalia.listDir(dir) or {} do
    local path = `{dir}/{name}`
    local info = noctalia.fileInfo(path)

    if not known[name] then
      remove(path) -- its card is gone
    elseif info then
      table.insert(files, { path = path, size = info.size, mtime = info.mtime })
    end
  end

  return files
end

-- Drops files of deleted cards, then the oldest ones until the cache fits its limit.
function M.trim(app: App)
  local dir = directory()

  if dir == nil or not noctalia.fileExists(dir) then
    return
  end

  local files = listKnown(app, dir)

  table.sort(files, function(a: File, b: File)
    return a.mtime > b.mtime
  end)

  local room = apps.setting("cache_max_mb", DEFAULT_LIMIT_MB) * BYTES_PER_MB

  for _, file in files do
    room -= file.size

    if room < 0 then
      remove(file.path)
    end
  end
end

return table.freeze(M)
