--!strict
-- What this computer has for a room, without asking for a permission.

local engine = require("./engine.luau")
local gpu = require("./gpu.luau")
local opening = require("./opening.luau")
local options = require("../lib/options.luau")
local plan = require("../lib/plan.luau")
local room = require("../lib/room.luau")
local tailscale = require("./tailscale.luau")

local NAMES = { podman = "Podman", docker = "Docker" }

local M = {}

local function because(reason: string): string
  return noctalia.tr(`reason.{reason}`)
end

local function checkEngine(found: engine.Found): room.Check
  local problem = found.problem
  local detail = if found.name then NAMES[found.name] else ""

  if problem then
    detail = `{noctalia.tr(`problem.{problem}.title`)}. {noctalia.tr(`problem.{problem}.advice`)}`
  end

  return {
    name = "engine",
    isOk = problem == nil,
    isOptional = false,
    detail = detail,
    fix = if problem == "docker_off" or problem == "docker_access" then problem else nil,
  }
end

local function checkGpu(own: options.Options, name: plan.EngineName): room.Check
  local reason: string? = "gpu_unwanted"

  if own.gpu ~= "off" then
    local _, found = gpu.find(name)
    reason = found
  end

  return {
    name = "gpu",
    isOk = reason == nil,
    isOptional = own.gpu ~= "nvidia",
    detail = if reason then because(reason) else "",
    fix = nil,
  }
end

-- The user of the session, or root, may change what Tailscale serves.
local function isOperator(): boolean
  local preferences = tailscale.preferences()
  local operator = if type(preferences) == "table" then preferences.OperatorUser else nil
  local user = noctalia.getenv("USER")

  return preferences == nil or user == nil or user == "root" or operator == user
end

local function tailscaleReason(own: options.Options): string?
  if own.tailscale == "off" then
    return "tailscale_unwanted"
  end

  local _, reason = tailscale.find()

  if reason then
    return reason
  end

  return if isOperator() then nil else "tailscale_access"
end

local function checkTailscale(own: options.Options): room.Check
  local reason = tailscaleReason(own)

  return {
    name = "tailscale",
    isOk = reason == nil,
    isOptional = own.tailscale ~= "on",
    detail = if reason then because(reason) else "",
    fix = if reason == "tailscale_access" then "operator" else nil,
  }
end

local function checkPorts(own: options.Options): room.Check
  local taken: { string } = {}

  if opening.isPortTaken("tcp", "127.0.0.1", own.httpPort) then
    table.insert(taken, tostring(own.httpPort))
  end

  if opening.isPortTaken("udp", "127.0.0.1", own.webrtcPort) then
    table.insert(taken, tostring(own.webrtcPort))
  end

  return {
    name = "ports",
    isOk = #taken == 0,
    isOptional = false,
    detail = if #taken > 0 then noctalia.tr("reason.port", { port = table.concat(taken, ", ") }) else "",
    fix = nil,
  }
end

function M.check(isOpen: boolean): ({ room.Check }, { string }, { room.Local })
  local own = options.read(noctalia.getConfig)
  local found = engine.find(own.engine)
  local checks = { checkEngine(found) }
  local isReady = found.name ~= nil and found.problem == nil

  if isReady then
    table.insert(checks, checkGpu(own, found.name :: plan.EngineName))
  end

  local network = checkTailscale(own)
  table.insert(checks, network)

  if network.isOk and isReady and tailscale.isBlocked(found.name :: plan.EngineName, own.webrtcPort) then
    table.insert(
      checks,
      {
        name = "firewall",
        isOk = false,
        isOptional = true,
        detail = because("firewall"),
        fix = "firewall",
      } :: room.Check
    )
  end

  if not isOpen then
    table.insert(checks, checkPorts(own))
  end

  if not isReady then
    return checks, {}, {}
  end

  local name = found.name :: plan.EngineName

  return checks, engine.volumes(name), engine.images(name)
end

return table.freeze(M)
