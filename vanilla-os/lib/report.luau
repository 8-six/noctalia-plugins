--!strict
-- What someone who helps needs to know, in English and as plain text for a bug report. It leaves out the names of the
-- computer and of the user.

local container = require("./container.luau")
local flatpak = require("./flatpak.luau")
local keys = require("./keys.luau")
local problem = require("./problem.luau")
local progress = require("./progress.luau")
local snapshot = require("./snapshot.luau")

export type Facts = {
  current: snapshot.Snapshot,
  apps: flatpak.Apps?,
  containers: { container.Container },
  told: keys.Progress,
  freeBytes: number?,
}

local LOG_LINES = 40
local GIGABYTE = 1e9

local M = {}

local function date(milliseconds: number?): string
  return if milliseconds then os.date("!%Y-%m-%d %H:%M UTC", milliseconds // 1000) :: string else "never"
end

local function reason(found: problem.Problem?): string
  if found == nil then
    return "none"
  end

  return if found.line ~= "" then `{found.cause}: {found.line}` else found.cause
end

local function names(list: { string }): string
  return if #list > 0 then table.concat(list, ", ") else "none"
end

local function system(current: snapshot.Snapshot): { string }
  local version, about = current.version, current.system
  local last = current.last
  local lines = {
    `State: {current.phase}`,
    `Problem: {reason(current.problem)}`,
    `Problem of the last check: {reason(current.checkProblem)}`,
    `Last failure: {if last then `{date(last.at)}, {reason(last.problem)}` else "none"}`,
    `Last check: {date(current.checkedAt)}`,
    `Automatic updates: {current.schedule or "unknown"}{if current.isBlocked then ", blocked" else ""}`,
  }

  if version then
    table.insert(lines, 1, `Root: {version.root}, image {version.digest}`)
  end

  if about then
    table.insert(lines, `Kernel: {about.kernel}`)
    table.insert(lines, `Packages added: {names(about.added)}; removed: {names(about.removed)}`)
  end

  return lines
end

local function section(title: string, log: { string }): { string }
  local lines = { "", `--- {title}` }
  local last = progress.last(log, LOG_LINES)

  return table.move(last, 1, #last, #lines + 1, lines)
end

function M.of(facts: Facts): string
  local lines = system(facts.current)
  local told, apps = facts.told, facts.apps

  local function add(more: { string })
    table.move(more, 1, #more, #lines + 1, lines)
  end

  if facts.freeBytes then
    table.insert(lines, string.format("Free in /var: %.1f GB", facts.freeBytes / GIGABYTE))
  end

  if apps and apps.problem then
    table.insert(lines, `Apps: {reason(apps.problem)}`)
  end

  for _, current in facts.containers do
    if current.problem then
      local manager = if current.subsystem then current.subsystem.manager else "apt"
      table.insert(lines, `{current.id} ({manager}): {reason(current.problem)}`)
    end
  end

  if told.system then
    local log: { string } = {}

    for i, line in told.system.lines do
      log[i] = if line.time then `{line.time} {line.text}` else line.text
    end

    add(section("ABRoot", log))
  end

  for id, log in told.logs do
    if log then
      add(section(id, log))
    end
  end

  return table.concat(lines, "\n")
end

return table.freeze(M)
