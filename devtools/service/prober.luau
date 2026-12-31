--!strict
-- Tries proxies: whether a request goes through, how long it takes, and where it comes out.

local commands = require("./commands.luau")
local curl = require("../lib/curl.luau")
local files = require("../lib/files.luau")
local plan = require("../lib/plan.luau")
local proxies = require("../lib/proxies.luau")

export type Results = { [string]: proxies.Result }

local CONFIG = `{files.PRIVATE}/proxies.conf`
local TOLD = `{files.PRIVATE}/proxies.txt`
local EXIT = `{files.PRIVATE}/exit-`

local job = commands.job()

local M = {}

-- All of them at once. `onNews` runs after each answer. `service` tells the address that asks it.
function M.try(runner: plan.Runner, service: string, list: { proxies.Proxy }, results: Results, onNews: () -> ())
  local private, exit = files.path(files.PRIVATE) or "", files.path(EXIT) or ""
  noctalia.writeFile(files.path(CONFIG) or "", curl.proxiesConfig(list, service, exit))

  for _, proxy in list do
    noctalia.writeFile(exit .. proxy.id, "")
    results[proxy.id] = { isTrying = true }
  end

  onNews()

  local function take(line: string)
    local id = string.match(line, "^(%d+) ")
    local found, result = proxies.result(line, noctalia.readFile(exit .. (id or "")) or "")

    if found then
      results[found] = result
    end
  end

  local told = files.path(TOLD) or ""
  local words = { "sh", "-c", '"$@" | tee "$0"', told }
  local command = plan.run(runner, "curl", { private }, { "-q", "--config", files.path(CONFIG) or "" })
  local _, last = commands.follow(job, table.move(command, 1, #command, #words + 1, words), function(line)
    take(line)
    onNews()
  end)

  -- Many that end at once are more than the stream takes.
  for line in string.gmatch(noctalia.readFile(told) or "", "[^\n]+") do
    take(line)
  end

  for _, proxy in list do
    noctalia.removeFile(exit .. proxy.id)

    if results[proxy.id].isTrying then
      results[proxy.id] = { isTrying = false, problem = "other", line = last }
    end
  end

  noctalia.removeFile(files.path(CONFIG) or "")
  noctalia.removeFile(told)
end

return table.freeze(M)
