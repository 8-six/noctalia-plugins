--!strict
-- Commands that may take longer than the host waits for. They run without a callback, so they go on
-- when the shell restarts, and leave their output and exit code in files of the plugin's data.

local log = require("../lib/log.luau")
local shell = require("../lib/shell.luau")

-- `output` has only the lines that tell how it went.
export type Result = { exitCode: number, output: string }

local OUTPUT, END, EXIT, PID = ".out", ".end", ".exit", ".pid"

local M = {}

local folder: string? = nil

local function base(name: string): string?
  if folder == nil then
    local dir, err = noctalia.pluginDataDir()

    if dir == nil then
      log.warn(`no data directory: {err}`)
      return nil
    end

    folder = dir
  end

  return `{folder}/{name}`
end

function M.start(name: string, command: { string }): boolean
  local path = base(name)

  if path == nil then
    return false
  end

  noctalia.removeFile(path .. EXIT)

  return noctalia.runAsync(shell.command(shell.JOB, path, command))
end

-- Where a job writes what it prints, also after it has ended.
function M.output(name: string): string?
  local path = base(name)

  return if path then path .. OUTPUT else nil
end

-- Also for a job from before a restart of the shell. After one of the computer, the number can be of another program.
function M.isRunning(name: string): boolean
  local path = base(name)
  local pid = if path then noctalia.readFile(path .. PID) else nil
  local command = if pid then noctalia.readFile(`/proc/{noctalia.string.trim(pid)}/cmdline`) else nil

  return path ~= nil and command ~= nil and string.find(command, path, 1, true) ~= nil
end

-- The result of a job that has ended, once: reading it removes it, before anything that could fail each time. nil while
-- it runs.
function M.take(name: string): Result?
  local path = base(name)

  if path == nil or not noctalia.fileExists(path .. EXIT) then
    return nil
  end

  local exitCode = noctalia.readFile(path .. EXIT)
  noctalia.removeFile(path .. EXIT)

  return { exitCode = tonumber(exitCode or "") or -1, output = noctalia.readFile(path .. END) or "" }
end

return table.freeze(M)
