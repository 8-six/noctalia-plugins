--!strict
-- What needs an administrator. Polkit asks for the password, and shows the command that it is for.

local commands = require("./commands.luau")
local files = require("../lib/files.luau")
local operator = require("../shared/operator.luau")
local room = require("../lib/room.luau")
local storage = require("../shared/storage.luau")

local DISMISSED = 126 -- of pkexec
local UFW = "/usr/sbin/ufw" -- which the PATH of a session may not have

local M = {}

local function ask(task: commands.Task, command: { string }, cause: room.Cause)
  task.step("permission")

  local code, line = commands.follow(task, command)

  if code == DISMISSED then
    commands.fail("denied")
  elseif code ~= 0 then
    commands.fail(cause, line)
  end

  task.step("checking")
end

function M.startDocker(task: commands.Task)
  ask(task, { "pkexec", "systemctl", "start", "docker" }, "docker_off")
end

-- Until Docker or the computer restarts. The group of Docker would allow it for good, and only after a new login.
function M.allowDocker(task: commands.Task, socket: string)
  ask(task, { "sh", "-c", 'exec pkexec chown "$(id -u)" "$1"', "sh", socket }, "docker_access")
end

-- Tailscale remembers who may change what it serves. `preferences` are those of now.
function M.allowServe(task: commands.Task, preferences: any)
  ask(task, operator.allow(preferences), "tailscale")
end

function M.allowVideo(task: commands.Task, port: number)
  local program = if noctalia.fileExists(UFW) then UFW else "ufw"
  local rule = { "allow", "in", "on", "tailscale0", "to", "any", "port", tostring(port), "proto", "udp" }
  ask(task, table.move(rule, 1, #rule, 3, { "pkexec", program }), "unknown")
  storage.write(files.FIREWALL, { port = port })
end

-- Only an administrator can read the rules, so the plugin remembers its own.
function M.isVideoAllowed(port: number): boolean
  local known = storage.read(files.FIREWALL)

  return type(known) == "table" and known.port == port
end

return table.freeze(M)
