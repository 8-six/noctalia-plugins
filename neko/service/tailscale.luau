--!strict
-- The way in for others: `tailscale serve` leads an address of the tailnet to the room on this computer.

local commands = require("./commands.luau")
local files = require("../lib/files.luau")
local permissions = require("./permissions.luau")
local plan = require("../lib/plan.luau")
local storage = require("../shared/storage.luau")
local tailnet = require("../lib/tailnet.luau")

local UFW = "/etc/ufw/ufw.conf"
local GONE = "handler does not exist" -- the computer has another name now

local isRefused = false -- to be asked for the permission again, until the shell restarts

local M = {}

local function ask(command: { string }): any
  local result = commands.run(command)

  return if result.exitCode == 0 then (noctalia.json.decode(result.stdout)) else nil
end

local function served(): any
  return ask({ "tailscale", "serve", "status", "--json" })
end

function M.isInstalled(): boolean
  return noctalia.commandExists("tailscale")
end

function M.find(): (tailnet.Node?, tailnet.Reason?)
  if not M.isInstalled() then
    return nil, "tailscale_missing"
  end

  return tailnet.node(ask({ "tailscale", "status", "--json" }))
end

-- The addresses that the plugin has to give back.
function M.pages(): { tailnet.Page }
  local found = storage.read(files.PAGES)
  local pages: { tailnet.Page } = {}

  for _, page in if type(found) == "table" then found :: { any } else {} do
    if type(page) == "table" and type(page.host) == "string" and type(page.port) == "number" then
      table.insert(pages, page)
    end
  end

  return pages
end

function M.keep(pages: { tailnet.Page })
  storage.write(files.PAGES, pages)
end

function M.conflict(page: tailnet.Page): tailnet.Conflict?
  return tailnet.conflict(served(), page, M.pages())
end

local function release(page: tailnet.Page): boolean
  -- Somebody else may have changed it since.
  if not M.isInstalled() or not tailnet.leadsTo(served(), page) then
    return true
  end

  local result = commands.run({ "tailscale", "serve", `--https={page.port}`, "--set-path=/", "off" })

  return result.exitCode == 0 or string.find(result.stderr, GONE, 1, true) ~= nil
end

-- Gives back all addresses. Those that Tailscale does not let go stay for the next time.
function M.releaseAll(): boolean
  local remaining: { tailnet.Page } = {}

  for _, page in M.pages() do
    if not release(page) then
      table.insert(remaining, page)
    end
  end

  M.keep(remaining)

  return #remaining == 0
end

-- nil when others can enter now.
local function serve(page: tailnet.Page): (tailnet.Reason?, string)
  local result = commands.run({ "tailscale", "serve", "--bg", "--yes", `--https={page.port}`, page.target })

  if result.exitCode == 0 and not result.timedOut then
    return nil, ""
  end

  local isDenied = string.find(string.lower(result.stderr), "denied", 1, true)

  return if isDenied then "tailscale_access" else "tailscale_failed", commands.lastLine(result.stderr)
end

-- As `serve`, and asks polkit when Tailscale does not let this user change it.
function M.serve(task: commands.Task, page: tailnet.Page): (tailnet.Reason?, string)
  task.step("publishing")

  local reason, line = serve(page)

  if reason == "tailscale_access" and not isRefused then
    isRefused = not pcall(permissions.allowServe, task)
    task.step("publishing")

    if not isRefused then
      return serve(page)
    end
  end

  return reason, line
end

function M.preferences(): any
  return ask({ "tailscale", "debug", "prefs" })
end

-- The video goes straight to the port, which ufw closes. What Docker publishes does not pass through ufw.
function M.isBlocked(engine: plan.EngineName, port: number): boolean
  local ufw = if engine == "podman" and noctalia.fileExists(UFW) then noctalia.readFile(UFW) else nil

  return ufw ~= nil and tailnet.isBlocked(M.preferences(), ufw) and not permissions.isVideoAllowed(port)
end

return table.freeze(M)
