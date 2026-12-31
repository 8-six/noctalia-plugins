--!strict
-- What the three designs of the updates have in common. Vanilla OS has three areas that are updated in ways of their
-- own: the system, with a restart; the apps, at once; and the subsystems, of which nobody knows whether they have
-- something new.

local actions = require("../lib/actions.luau")
local checklist = require("./checklist.luau")
local container = require("../lib/container.luau")
local flatpak = require("../lib/flatpak.luau")
local motion = require("./motion.luau")
local selection = require("../lib/selection.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Id = "apps" | "containers"
export type Handlers = {
  run: (actions.Action) -> (),
  choose: (ids: { string }, isChecked: boolean) -> (),
  update: (ids: { string }) -> (),
  open: (Id) -> (), -- or close, when it is open
}

export type View = {
  data: checklist.Data,
  choices: selection.Choices,
  opened: Id?,
  canAct: boolean, -- false while a question waits for its answer
  state: motion.Motion,
  width: number,
  handlers: Handlers,
}

export type Area = {
  id: Id,
  glyph: string,
  name: string,
  detail: string,
  hasFailed: boolean,
  rows: { checklist.Row },
  ids: { string }, -- what can start now
}

type Button = { action: actions.Action, label: string, variant: "primary" | "outline" }

local NAMED = 2
local BUTTONS: { [snapshot.Phase]: Button? } = {
  unknown = { action = "check", label = "action.check", variant = "outline" },
  downloading = { action = "cancel", label = "step.cancel", variant = "outline" },
  ready = { action = "restart", label = "action.restart", variant = "primary" },
}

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

local function appsDetail(apps: flatpak.Apps): string
  if apps.updating then
    return noctalia.tr("apps.updating")
  elseif apps.hasCheckFailed then
    return noctalia.tr("apps.not_checked")
  elseif flatpak.hasFailed(apps) then
    return noctalia.tr("apps.failed")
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
function M.apps(data: checklist.Data): Area?
  local apps = data.apps

  if apps == nil then
    return nil
  end

  local rows = checklist.apps(apps)

  return {
    id = "apps",
    glyph = "apps",
    name = noctalia.tr("areas.apps"),
    detail = appsDetail(apps),
    hasFailed = apps.updating == nil and (apps.hasCheckFailed or flatpak.hasFailed(apps)),
    rows = rows,
    ids = idsOf(rows),
  }
end

function M.hasFailed(current: container.Container): boolean
  return current.result == "failed" and not current.isUpdating
end

-- nil without any.
function M.containers(data: checklist.Data): Area?
  local rows = checklist.containers(data.containers)
  local failed: { checklist.Row }, running = {}, false

  if #rows == 0 then
    return nil
  end

  for i, current in data.containers do
    running = running or current.isUpdating

    if M.hasFailed(current) then
      table.insert(failed, rows[i])
    end
  end

  local detail = names(rows)

  if running then
    detail = noctalia.tr("apps.updating")
  elseif #failed > 0 then
    detail = `{names(failed)}: {string.lower(noctalia.tr("apps.not_updated"))}`
  end

  return {
    id = "containers",
    glyph = "stack-2",
    name = noctalia.tr("areas.containers"),
    detail = detail,
    hasFailed = not running and #failed > 0,
    rows = rows,
    ids = idsOf(rows),
  }
end

function M.updateButton(view: View, ids: { string }, words: string, isMain: boolean, isEnabled: boolean): UiNode
  return ui.button({
    key = "update",
    text = words,
    glyph = "download",
    fontSize = style.TYPE.caption,
    variant = if isMain then "primary" else "outline",
    controlSize = "sm",
    contentAlign = "center",
    enabled = isEnabled and view.canAct,
    onClick = function()
      if motion.takesClicks(view.state) then
        view.handlers.update(ids)
      end
    end,
  })
end

-- What the system waits for from the user, other than an update that can start.
function M.systemButton(view: View): UiNode?
  local button = BUTTONS[view.data.current.phase]

  if button == nil then
    return nil
  end

  return ui.button({
    key = button.action,
    text = noctalia.tr(button.label),
    glyph = text.actionGlyph(button.action),
    fontSize = style.TYPE.caption,
    variant = button.variant,
    controlSize = "sm",
    contentAlign = "center",
    enabled = view.canAct and not view.data.current.isChecking,
    onClick = function()
      if motion.takesClicks(view.state) then
        view.handlers.run(button.action)
      end
    end,
  })
end

-- The button that updates what is checked. nil when nothing can be.
function M.main(view: View): UiNode?
  local data = view.data
  local checked = selection.checked(selection.ids(data.current.phase, data.apps, data.containers), view.choices)

  if #checked == 0 then
    return nil
  end

  local isMain = BUTTONS[data.current.phase] == nil

  return M.updateButton(view, checked, noctalia.trp("updates.update", #checked), isMain, true)
end

return table.freeze(M)
