--!strict
-- How polkit lets the user change Tailscale. A login starts an account that nobody else may use yet, not even the
-- operator of the one before, so the login itself needs an administrator and names the operator.

local UFW = "/etc/ufw/ufw.conf"
local OFF = 0 -- of NetfilterMode
local ALLOW = "tailscale set"
local LOGIN = "tailscale login --timeout=10m" -- a page that nobody opens; only root could end it before

local M = {}

-- `content` is of ufw.conf.
function M.isFirewallOn(content: string?): boolean
  return content ~= nil and string.find(`\n{content}`, "\n%s*ENABLED=[\"']?yes") ~= nil
end

function M.ufw(): string?
  return if noctalia.fileExists(UFW) then noctalia.readFile(UFW) else nil
end

-- Vanilla OS leaves the tailnet to ufw, which only sees it when Tailscale adds no rules of its own. Elsewhere that could
-- close what the user opens to the tailnet, and an exit node or a subnet router needs those rules.
-- `preferences` is what `tailscale debug prefs` says.
function M.leavesFirewall(preferences: any, isVanilla: boolean, isFirewallOn: boolean): boolean
  local own = if type(preferences) == "table" then preferences else {}
  local isRouter = type(own.AdvertiseRoutes) == "table" and next(own.AdvertiseRoutes) ~= nil

  return own.NetfilterMode == OFF or (isVanilla and isFirewallOn and not isRouter)
end

local function command(words: string, preferences: any): { string }
  local leaves = M.leavesFirewall(preferences, noctalia.commandExists("abroot"), M.isFirewallOn(M.ufw()))
  local mode = if leaves then " --netfilter-mode=off" else ""

  return { "sh", "-c", `exec pkexec {words} --operator="$(id -un)"{mode}` }
end

function M.allow(preferences: any): { string }
  return command(ALLOW, preferences)
end

function M.login(preferences: any): { string }
  return command(LOGIN, preferences)
end

return table.freeze(M)
