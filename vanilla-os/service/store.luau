--!strict
-- What the plugin remembers between two starts of the shell, in state.json of its data directory.

export type Memory = {
  digest: string?, -- the version the last check was about
  hasUpdate: boolean?,
  checkedAt: number?,
  startedAt: number?, -- seconds; of the update that runs or waits for a restart
  notified: string?, -- the last notification, so that it is not sent twice
}

local FILE = "state.json"

local M = {}

local function path(): string?
  local dir = noctalia.pluginDataDir()

  return if dir then `{dir}/{FILE}` else nil
end

function M.load(): Memory
  local file = path()
  local content = if file and noctalia.fileExists(file) then noctalia.readFile(file) else nil
  local saved = if content then noctalia.json.decode(content) else nil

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
  local file, content = path(), noctalia.json.encode(memory)

  if file == nil or content == nil then
    return
  end

  local isWritten, err = noctalia.writeFile(`{file}.tmp`, content)

  if isWritten then
    isWritten, err = noctalia.renameFile(`{file}.tmp`, file)
  end

  if not isWritten then
    noctalia.log(`vanilla-os: cannot save its state: {err}`)
  end
end

return table.freeze(M)
