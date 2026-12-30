--!strict
-- Commands that may take longer than the host waits for. They run without a callback, so they go on
-- when the shell restarts, and leave their output and exit code in files of the plugin's data.

local log = require("../lib/log.luau")

export type Result = { exitCode: number, output: string }

local OUTPUT, EXIT = ".out", ".exit"

-- $0 is the path the files start with, "$@" the command. The exit code appears whole or not at all.
local SCRIPT = [["$@" >"$0.out" 2>&1; echo $? >"$0.tmp"; mv "$0.tmp" "$0.exit"]]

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
  local argv = { "sh", "-c", SCRIPT, path }
  table.move(command, 1, #command, #argv + 1, argv)

  return noctalia.runAsync(argv)
end

-- The result of a job that has ended, once: reading it removes it. nil while it runs.
function M.take(name: string): Result?
  local path = base(name)

  if path == nil or not noctalia.fileExists(path .. EXIT) then
    return nil
  end

  local exitCode = noctalia.readFile(path .. EXIT)
  local output = noctalia.readFile(path .. OUTPUT)
  noctalia.removeFile(path .. EXIT)

  return { exitCode = tonumber(exitCode or "") or -1, output = output or "" }
end

return table.freeze(M)
