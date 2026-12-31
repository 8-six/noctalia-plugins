--!strict
-- What Podman and Docker say, and what it means.

local plan = require("./plan.luau")

export type Problem = "podman_root" | "docker_off" | "docker_access" | "engine_failed"

local SOCKET = "/var/run/docker.sock"

local M = {}

-- The engines to try, the best one first.
function M.wanted(setting: string): { plan.EngineName }
  if setting == "podman" or setting == "docker" then
    return { setting :: plan.EngineName }
  end

  return { "podman" :: plan.EngineName, "docker" }
end

-- The command whose answer `problem` reads.
function M.probe(engine: plan.EngineName): { string }
  local format = if engine == "podman" then "{{.Host.Security.Rootless}}" else "{{.ServerVersion}}"

  return { engine, "info", `--format={format}` }
end

-- nil when the engine is ready.
function M.problem(engine: plan.EngineName, exitCode: number, output: string, errors: string): Problem?
  if engine == "podman" then
    if exitCode ~= 0 then
      return "engine_failed"
    end

    return if noctalia.string.trim(output) == "true" then nil else "podman_root"
  end

  local words = string.lower(errors)

  if string.find(words, "permission denied", 1, true) then
    return "docker_access"
  elseif string.find(words, "cannot connect", 1, true) or string.find(words, "failed to connect", 1, true) then
    return "docker_off"
  end

  return if exitCode == 0 then nil else "engine_failed"
end

-- The socket that Docker was not allowed to open.
function M.socket(errors: string): string
  return string.match(errors, "unix://(/[%w%._/%-]+)") or SOCKET
end

-- What ended a start of the container.
function M.cause(errors: string): "port" | "start"
  local words = string.lower(errors)

  for _, mark in { "address already in use", "port is already allocated", "ports are not available" } do
    if string.find(words, mark, 1, true) then
      return "port"
    end
  end

  return "start"
end

-- Whether an image has this digest, from its RepoDigests.
function M.hasDigest(digests: any, digest: string): boolean
  for _, known in if type(digests) == "table" then digests :: { any } else {} do
    if string.find(tostring(known), digest, 1, true) then
      return true
    end
  end

  return false
end

return table.freeze(M)
