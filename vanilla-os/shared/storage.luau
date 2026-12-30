--!strict
-- JSON files in the data directory of the plugin. A write is atomic: a temporary file, then a rename.

local M = {}

local function pathOf(name: string): (string?, string?)
  local dir, err = noctalia.pluginDataDir()

  if dir == nil then
    return nil, err or "the plugin data folder is not available"
  end

  return `{dir}/{name}`, nil
end

-- What the file holds, or nil without a file that can be read. Anyone can edit it, so check every field.
function M.read(name: string): any
  local path = pathOf(name)
  local content = if path and noctalia.fileExists(path) then noctalia.readFile(path) else nil

  return if content then noctalia.json.decode(content) else nil
end

function M.write(name: string, value: any): (boolean, string?)
  local path, pathErr = pathOf(name)

  if path == nil then
    return false, pathErr
  end

  local content, encodeErr = noctalia.json.encode(value, true)

  if content == nil then
    return false, encodeErr
  end

  local temporary = `{path}.tmp`
  local isWritten, writeErr = noctalia.writeFile(temporary, `{content}\n`)

  if not isWritten then
    return false, writeErr
  end

  local isRenamed, renameErr = noctalia.renameFile(temporary, path)

  if not isRenamed then
    noctalia.removeFile(temporary)
  end

  return isRenamed, renameErr
end

return table.freeze(M)
