--!strict
-- The plugin was once "8-six/noctalia-grafana". Its data folder is a sibling of ours, so the first
-- run copies the configuration and the password files. The old folder is left untouched.

local log = require("../lib/log.luau")

local OLD_FOLDER = "noctalia-grafana"

local M = {}

local function copy(from: string, to: string): boolean
  local text = noctalia.readFile(from)

  if text == nil then
    return false
  end

  local ok, err = noctalia.writeFile(to, text)

  if not ok then
    log.error(`could not copy data from the old plugin: {err}`)
  end

  return ok
end

-- True when there was something to bring over.
function M.run(): boolean
  local dir = noctalia.pluginDataDir()

  if dir == nil or noctalia.fileExists(dir .. "/config.json") then
    return false
  end

  local old = `{string.gsub(dir, "/[^/]+/?$", "")}/{OLD_FOLDER}`

  if not noctalia.fileExists(old .. "/config.json") then
    return false
  end

  if noctalia.fileExists(old .. "/secrets") then
    noctalia.mkdirAll(dir .. "/secrets")

    for _, name in noctalia.listDir(old .. "/secrets") or {} do
      copy(`{old}/secrets/{name}`, `{dir}/secrets/{name}`)
    end
  end

  -- Last, because a config.json here means the migration is done.
  return copy(old .. "/config.json", dir .. "/config.json")
end

return table.freeze(M)
