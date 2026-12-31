--!strict
-- Whether a room can draw with an NVIDIA card. Neko starts without one, and would fail only when somebody enters.

local commands = require("./commands.luau")
local plan = require("../lib/plan.luau")

export type Reason = "gpu_device" | "gpu_driver"

local DEVICE = "nvidia.com/gpu"
local FOLDERS = { "/etc/cdi", "/var/run/cdi" }
local VERSION = { "nvidia-smi", "--query-gpu=driver_version", "--format=csv,noheader" }

local M = {}

-- The files that Podman reads too.
local function hasDevice(): boolean
  for _, folder in FOLDERS do
    for _, name in if noctalia.fileExists(folder) then noctalia.listDir(folder) or {} else {} do
      local isRead = string.find(name, "%.json$") or string.find(name, "%.yaml$")
      local content = if isRead then noctalia.readFile(`{folder}/{name}`) else nil

      if content and string.find(content, DEVICE, 1, true) then
        return true
      end
    end
  end

  return false
end

local function isReachable(engine: plan.EngineName): boolean
  if engine == "podman" then
    return hasDevice()
  end

  return string.find(commands.run({ "docker", "info", "--format={{json .Runtimes}}" }).stdout, "nvidia") ~= nil
end

-- The encoder to use, or why there is none.
function M.find(engine: plan.EngineName): (string?, Reason?)
  if not noctalia.commandExists(VERSION[1]) then
    return nil, "gpu_driver"
  elseif not isReachable(engine) then
    return nil, "gpu_device"
  end

  local result = commands.run(VERSION)
  local encoder = if result.exitCode == 0 then plan.encoder(result.stdout) else nil

  return encoder, if encoder then nil else "gpu_driver"
end

return table.freeze(M)
