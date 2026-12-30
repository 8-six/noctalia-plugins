--!strict
-- What the plugin remembers between two starts of the shell, in state.json of its data directory.

local log = require("../lib/log.luau")
local storage = require("../shared/storage.luau")

export type Memory = {
  digest: string?, -- the version the last check was about
  hasUpdate: boolean?,
  checkedAt: number?,
  startedAt: number?, -- seconds; of the update that runs or waits for a restart
  notified: string?, -- the last notification, so that it is not sent twice
}

local FILE = "state.json"

local M = {}

function M.load(): Memory
  local saved = storage.read(FILE)

  if type(saved) ~= "table" then
    return {}
  end

  return {
    digest = if type(saved.digest) == "string" then saved.digest else nil,
    hasUpdate = if type(saved.hasUpdate) == "boolean" then saved.hasUpdate else nil,
    checkedAt = if type(saved.checkedAt) == "number" then saved.checkedAt else nil,
    startedAt = if type(saved.startedAt) == "number" then saved.startedAt else nil,
    notified = if type(saved.notified) == "string" then saved.notified else nil,
  }
end

function M.save(memory: Memory)
  local isSaved, err = storage.write(FILE, memory)

  if not isSaved then
    log.warn(`cannot save its state: {err}`)
  end
end

return table.freeze(M)
