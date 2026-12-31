--!strict
-- The apps, which are updated at once, and the subsystems, of which nobody knows whether they have something new.

local actions = require("../lib/actions.luau")
local changes = require("../lib/changes.luau")
local checklist = require("./checklist.luau")
local flatpak = require("../lib/flatpak.luau")
local keys = require("../lib/keys.luau")
local motion = require("./motion.luau")
local problem = require("../lib/problem.luau")
local progress = require("../lib/progress.luau")
local selection = require("../lib/selection.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Id = "apps" | "containers"
export type Handlers = {
  run: (actions.Action) -> (),
  choose: (ids: { string }, isChecked: boolean) -> (),
  update: (ids: { string }) -> (),
  log: (id: string) -> (), -- "system", "apps" or a container
  changes: () -> (), -- shows them
  open: (Id) -> (), -- or close, when it is open
}

export type View = {
  data: checklist.Data,
  choices: selection.Choices,
  opened: Id?,
  told: keys.Progress,
  changes: { changes.Change },
  freeBytes: number?, -- in /var
  canAct: boolean, -- false while a question waits for its answer
  state: motion.Motion,
  width: number,
  handlers: Handlers,
}

export type Area = {
  id: Id,
  name: string,
  detail: string,
  hasFailed: boolean,
  rows: { checklist.Row },
  ids: { string }, -- what can start now
  log: string?, -- the one that matters most
}

local NAMED = 2
-- When the button of the system is not the one that matters.
local IS_CALM: { [snapshot.Phase]: boolean? } =
  { unsupported = true, unknown = true, current = true, downloading = true, installing = true, stopping = true }
local M = {}

local function idsOf(rows: { checklist.Row }): { string }
  local ids: { string } = {}

  for _, row in rows do
    if row.canCheck then
      table.insert(ids, row.id)
    end
  end

  return ids
end

local function names(rows: { checklist.Row }): string
  local first: { string } = {}

  for i = 1, math.min(NAMED, #rows) do
    first[i] = rows[i].name
  end

  local named = table.concat(first, ", ")

  return if #rows > NAMED then noctalia.tr("areas.more", { names = named, count = #rows - NAMED }) else named
end

-- The app it works on, by the name that the list has for it.
local function appUnderWay(apps: flatpak.Apps, lines: { string }): string
  local id, count = progress.app(lines)
  local total = if apps.updating then #apps.updating else 0

  if id == nil then
    return noctalia.tr("apps.updating")
  end

  local name = id

  for _, app in apps.list do
    if string.find(app.ref, `/{id}/`, 1, true) then
      name = app.name
    end
  end

  return noctalia.tr("progress.app", { name = name, count = count, total = math.max(count, total) })
end

-- Which ones failed, when Flatpak names them, and why.
local function appsFailure(apps: flatpak.Apps, found: problem.Problem): string
  local failed: { checklist.Row } = {}

  for i, row in checklist.apps(apps) do
    if table.find(apps.failed, apps.list[i].id) then
      table.insert(failed, row)
    end
  end

  local cause = text.cause(found)

  return if #failed > 0 then `{names(failed)}: {string.lower(cause)}` else cause
end

local function appsDetail(apps: flatpak.Apps, lines: { string }): string
  if apps.updating then
    return appUnderWay(apps, lines)
  elseif apps.checkProblem then
    return text.notChecked(apps.checkProblem)
  elseif apps.problem and flatpak.hasFailed(apps) then
    return appsFailure(apps, apps.problem)
  elseif apps.isChecking or not apps.hasChecked then
    return noctalia.tr(if apps.isChecking then "updates.checking" else "phase.unknown")
  elseif #apps.list == 0 then
    return noctalia.tr("apps.current")
  end

  local count = noctalia.trp("updates.count", #apps.list)
  local size = flatpak.total(apps.list)

  return if size then noctalia.tr("areas.total", { count = count, size = size }) else count
end

-- nil on a computer without Flatpak.
function M.apps(data: checklist.Data, told: keys.Progress): Area?
  local apps = data.apps

  if apps == nil then
    return nil
  end

  local rows = checklist.apps(apps)
  local lines = told.logs.apps

  return {
    id = "apps",
    name = noctalia.tr("areas.apps"),
    detail = appsDetail(apps, lines or {}),
    hasFailed = apps.updating == nil and (apps.checkProblem ~= nil or flatpak.hasFailed(apps)),
    rows = rows,
    ids = idsOf(rows),
    log = if lines and #lines > 0 then "apps" else nil,
  }
end

-- With failures, which ones. The cause is there when it is the same for all.
local function restingDetail(rows: { checklist.Row }, failed: { checklist.Row }): string
  if #failed == 0 then
    return names(rows)
  end

  local cause = failed[1].value

  for _, row in failed do
    if row.value ~= cause then
      cause = noctalia.tr("apps.not_updated")
    end
  end

  return `{names(failed)}: {string.lower(cause)}`
end

local function underWay(row: checklist.Row, lines: { string }?): string
  return `{row.name}: {if lines and #lines > 0 then lines[#lines] else noctalia.tr("apps.updating")}`
end

-- nil without any.
function M.containers(data: checklist.Data, told: keys.Progress): Area?
  local rows = checklist.containers(data.containers)
  local failed: { checklist.Row }, running: checklist.Row? = {}, nil

  if #rows == 0 then
    return nil
  end

  for i, current in data.containers do
    if current.isUpdating then
      running = running or rows[i]
    elseif current.result == "failed" then
      table.insert(failed, rows[i])
    end
  end

  local shown = running or failed[1]
  local lines = if shown then told.logs[shown.id] else nil

  return {
    id = "containers",
    name = noctalia.tr("areas.containers"),
    detail = if running then underWay(running, lines) else restingDetail(rows, failed),
    hasFailed = running == nil and #failed > 0,
    rows = rows,
    ids = idsOf(rows),
    log = if shown and lines then shown.id else nil,
  }
end

-- The button that updates what is checked. nil when nothing is.
function M.button(view: View): UiNode?
  local data = view.data
  local ids = selection.ids("current", data.apps, data.containers)
  local checked = selection.checked(ids, view.choices)

  if #checked == 0 then
    return nil
  end

  return ui.button({
    key = "update",
    text = noctalia.trp("updates.update", #checked),
    glyph = "download",
    fontSize = style.TYPE.caption,
    variant = if IS_CALM[data.current.phase] then "primary" else "outline",
    controlSize = "sm",
    contentAlign = "center",
    enabled = view.canAct,
    onClick = function()
      if motion.takesClicks(view.state) then
        view.handlers.update(checked)
      end
    end,
  })
end

return table.freeze(M)
