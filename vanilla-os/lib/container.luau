--!strict
-- The containers with the packages that are not part of the system image: the one of `vso`, and the subsystems that the
-- user makes with `apx`.

local problem = require("./problem.luau")

export type Container = {
  id: string, -- the name Podman has for it
  subsystem: Subsystem?, -- nil for VSO's
  isUpdating: boolean,
  result: ("updated" | "failed")?,
  problem: problem.Problem?, -- of a failure
  endedAt: number?,
}

export type Subsystem = { name: string, stack: string, manager: string }

local PREFIX = "apx-" -- of every id, also VSO's
local VSO = "apx-vso-native"
local DONE = "noctalia: up to date"

local MANAGERS = { "pacman", "apk", "zypper", "dnf", "apt" }

-- `apx upgrade` and `vso native upgrade` wait for an answer to the package manager's question, so the plugin runs this
-- in the container. A package manager can be installed next to the one of the distribution, so the first of the list
-- is the one that the stack names. Without a network, apt and zypper go on with the lists they have and end well, so
-- how the refresh went counts too.
local UPGRADE = [[
export DEBIAN_FRONTEND=noninteractive

upgrade() {
  status=0

  for manager in %s none; do
    if command -v "$manager" >/dev/null; then break; fi
  done

  case $manager in
    pacman) pacman -Syu --noconfirm || status=1 ;;
    apk) apk upgrade --update-cache --available || status=1 ;;
    zypper)
      zypper --non-interactive refresh || status=1
      zypper --non-interactive dup || status=1
      ;;
    dnf) dnf --assumeyes --refresh upgrade || status=1 ;;
    apt)
      apt-get --option APT::Update::Error-Mode=any update || status=1
      apt-get --assume-yes --option Dpkg::Options::=--force-confold upgrade || status=1
      ;;
    *) echo "no known package manager"; return 1 ;;
  esac

  return $status
}

upgrade </dev/null && echo "%s"
]]

-- The script goes through stdin, since `vso` and `apx` take every option after `run` as one of their own.
local SEND = [[script=$1; shift; printf %s "$script" | "$@"]]

local M = {
  VSO = VSO,
  EXISTS = table.freeze({ "podman", "container", "exists", VSO }) :: { string },
  SUBSYSTEMS = table.freeze({ "apx", "subsystems", "list", "--json" }) :: { string },
}

function M.isContainer(id: string): boolean
  return string.sub(id, 1, #PREFIX) == PREFIX
end

function M.new(id: string, subsystem: Subsystem?): Container
  return { id = id, subsystem = subsystem, isUpdating = false, result = nil, endedAt = nil }
end

-- What `apx subsystems list --json` answers, by name. nil when it is something else.
function M.subsystems(decoded: any): { Container }?
  if type(decoded) ~= "table" then
    return nil
  end

  local list: { Container } = {}

  for _, item in decoded do
    if type(item) == "table" and type(item.InternalName) == "string" and M.isContainer(item.InternalName) then
      local stack = if type(item.Stack) == "table" then item.Stack else {}
      local subsystem: Subsystem = {
        name = tostring(item.Name or item.InternalName),
        stack = tostring(stack.Name or ""),
        manager = tostring(stack.PkgManager or ""),
      }
      table.insert(list, M.new(item.InternalName, subsystem))
    end
  end

  table.sort(list, function(a: Container, b: Container)
    return a.id < b.id
  end)

  return list
end

-- The containers of `found`, with what is known of them. One that is being updated stays until that ends.
function M.merged(known: { Container }, found: { Container }): { Container }
  local list = table.clone(found)

  for _, old in known do
    local position: number? = nil

    for i, container in found do
      if container.id == old.id then
        position = i
      end
    end

    if position then
      local current = table.clone(old)
      current.subsystem = found[position].subsystem
      list[position] = current
    elseif old.isUpdating then
      table.insert(list, old)
    end
  end

  return list
end

function M.update(container: Container): { string }
  local subsystem = container.subsystem
  local manager = if subsystem then subsystem.manager else "apt"
  local order = table.concat(MANAGERS, " ")

  if table.find(MANAGERS, manager) then
    order = `{manager} {order}`
  end

  local argv = { "sh", "-c", SEND, "sh", string.format(UPGRADE, order, DONE) }
  local run = if subsystem
    then { "apx", subsystem.name, "run", "sudo", "sh" }
    else { "vso", "native", "run", "--no-reset", "sudo", "sh" }
  table.move(run, 1, #run, #argv + 1, argv)

  return argv
end

-- nil when it went well. `apx` succeeds too when the subsystem is gone, so the exit code alone does not tell.
function M.problem(exitCode: number, output: string): problem.Problem?
  if exitCode ~= 0 then
    return problem.of(output)
  end

  return if string.find(output, DONE, 1, true) then nil else problem.new("gone")
end

return table.freeze(M)
