--!strict
-- A file is written whole or not at all.

local testing = require("../../.tools/testing.luau")

local storage = require("../storage.luau")

local check = testing.check

local files: { [string]: string? } = {}
local dir: string? = "/data"
local canRename = true
local host = noctalia :: any

host.pluginDataDir = function(): string?
  return dir
end

host.fileExists = function(path: string): boolean
  return files[path] ~= nil
end

host.readFile = function(path: string): string?
  return files[path]
end

host.writeFile = function(path: string, content: string): boolean
  files[path] = content
  return true
end

host.removeFile = function(path: string): boolean
  files[path] = nil
  return true
end

host.renameFile = function(from: string, to: string): (boolean, string?)
  if not canRename then
    return false, "busy"
  end

  files[to], files[from] = files[from], nil

  return true, nil
end

host.json.decode = function(content: string): any
  return { content = content }
end

check("a file that is not there", storage.read("a.json"), nil)
check("written", storage.write("a.json", { 1 }), true)
check("only under its own name", files, { ["/data/a.json"] = "[1]\n" })
check("read back", storage.read("a.json"), { content = "[1]\n" })

canRename = false
local isWritten, err = storage.write("a.json", { 2 })
check("a failure is told", { isWritten, err } :: any, { false, "busy" })
check("and leaves the file as it was", files, { ["/data/a.json"] = "[1]\n" })

dir = nil
check("without a data directory", (storage.write("a.json", {})), false)

testing.finish()
