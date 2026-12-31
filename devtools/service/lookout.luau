--!strict
-- Looks at one host at a time, and tells what it finds as it comes.

local commands = require("./commands.luau")
local hosts = require("../lib/hosts.luau")
local plan = require("../lib/plan.luau")

local job = commands.job()

local M = {}

local function command(runner: plan.Runner, trusted: string, arguments: { string }): { string }
  local folder = `{noctalia.pluginDir()}/bridge`
  local folders = { folder }
  -- "-I" keeps the settings of the user's own Python out, and "-B" writes nothing beside the file.
  local all = { "-I", "-B", `{folder}/host.py`, table.unpack(arguments) }

  if trusted ~= "" then
    table.insert(all, `--trust={trusted}`)
    table.insert(folders, trusted)
  end

  return plan.run(runner, "python3", folders, all)
end

-- Fills in the host while it is looked at, which takes about 15 seconds.
function M.look(runner: plan.Runner, trusted: string, host: hosts.Host, onNews: () -> ())
  local arguments = { host.name }

  if host.port then
    table.insert(arguments, tostring(host.port))
  end

  commands.cancel(job)
  job = commands.job()

  local code, line = commands.follow(job, command(runner, trusted, arguments), function(said)
    hosts.merge(host, noctalia.json.decode(said))
    onNews()
  end)
  host.isBusy = false

  if code ~= 0 then
    commands.fail("host", line)
  end
end

-- What several servers say about the name.
function M.compare(runner: plan.Runner, host: hosts.Host)
  local result = commands.run(command(runner, "", { "--compare", host.name }))

  if result.exitCode ~= 0 then
    commands.fail("host", commands.lastLine(result.stderr))
  end

  hosts.merge(host, noctalia.json.decode(result.stdout))
end

-- Whose networks these addresses are of.
function M.owners(runner: plan.Runner, addresses: { string }): { [string]: hosts.Owner }
  local result = commands.run(command(runner, "", { "--owners", table.concat(addresses, ",") }))
  local told = noctalia.json.decode(result.stdout)

  return if type(told) == "table" and type(told.owners) == "table" then told.owners else {}
end

return table.freeze(M)
