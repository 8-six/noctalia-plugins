--!strict
-- Which disk the panels show the details of: the one chosen in a panel, or else the one of the settings.

local keys = require("./keys.luau")

local M = {}

local function file(): string?
  local dir = noctalia.pluginDataDir()
  return if dir then `{dir}/disk.json` else nil
end

-- Where the chosen one is mounted, or nil.
function M.chosen(): string?
  local path = file()
  local content = if path then noctalia.readFile(path) else nil
  local saved: any = if content then noctalia.json.decode(content) else nil

  return if type(saved) == "table" and type(saved.path) == "string" then saved.path else nil
end

function M.path(): string
  return M.chosen() or tostring(noctalia.getConfig("disk") or "/")
end

-- nil goes back to the one of the settings. The service hears of it at once.
function M.choose(mount: string?)
  local path, content = file(), noctalia.json.encode({ path = mount }, true)

  if path and content then
    noctalia.writeFile(path, `{content}\n`)
    noctalia.state.set(keys.DISK, noctalia.nowMs())
  end
end

return table.freeze(M)
