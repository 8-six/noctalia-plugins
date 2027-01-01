--!strict
-- Reads what was written down about the keys: often while the panel is open, and now and then for the widget.

local clock = require("../shared/clock.luau")
local session = require("./session.luau")
local uses = require("../lib/uses.luau")
local written = require("../lib/written.luau")

local OPEN_MS, CLOSED_MS = 2000, 60000
local MOST, MOST_LINES = 60, 400

local stamp = ""
local timer: clock.Timer? = nil

local M = {}

local function path(): string?
  local paths = session.paths()

  return if paths then `{paths.folder}/{written.USES}` else nil
end

local function shorten(file: string, content: string)
  local short = uses.shortened(content, MOST_LINES)

  if short and noctalia.writeFile(`{file}.tmp`, short) then
    noctalia.renameFile(`{file}.tmp`, file)
  end
end

-- True when there is something new to show. An account or a server that changed also changes what is known.
function M.read(isForced: boolean): boolean
  local file = path()
  local info = if file and noctalia.fileExists(file) then noctalia.fileInfo(file) else nil
  local seen = if info then `{info.size}:{info.mtime}` else ""

  if seen == stamp and not isForced then
    return false
  end

  stamp = seen
  local content = if info and file then noctalia.readFile(file) else nil
  session.state.uses = if content then uses.read(content, session.state.book, MOST) else {}

  if content and file then
    shorten(file, content)
  end

  return true
end

function M.clear()
  local file = path()

  if file and noctalia.fileExists(file) then
    noctalia.removeFile(file)
  end

  M.read(true)
  session.publish()
end

function M.follow()
  if timer then
    clock.cancel(timer)
  end

  if M.read(false) then
    session.publish()
  end

  timer = clock.after(if session.isPanelOpen then OPEN_MS else CLOSED_MS, M.follow)
end

return M
