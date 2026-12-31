--!strict
-- [[launcher_provider]] "vos": the state of the system, and what can be done about it.

local actions = require("./lib/actions.luau")
local client = require("./lib/client.luau")
local container = require("./lib/container.luau")
local flatpak = require("./lib/flatpak.luau")
local snapshot = require("./lib/snapshot.luau")
local text = require("./ui/text.luau")

local STATUS = "status"
local STATUS_SCORE = 100
local APP_PREFIX = "app:"
local APP_SCORE = 50
local CONTAINER_SCORE = 10
local ORDER_WEIGHT = 0.01

local function statusResult(current: snapshot.Snapshot): LauncherResult
  return {
    id = STATUS,
    title = text.title(current.phase),
    subtitle = text.lastCheck(current),
    glyph = text.look(current.phase).glyph,
    score = STATUS_SCORE,
  }
end

local function appResults(wanted: string): { LauncherResult }
  local apps = client.apps()
  local list: { LauncherResult } = {}

  if apps == nil or apps.updating or #apps.list == 0 then
    return list
  end

  local function add(target: string, title: string, subtitle: string, glyph: string, icon: string?)
    local score = if wanted == "" then APP_SCORE - #list * ORDER_WEIGHT else noctalia.fuzzyScore(wanted, title)

    if score then
      table.insert(list, {
        id = `{APP_PREFIX}{target}`,
        title = title,
        subtitle = subtitle,
        icon = icon,
        glyph = if icon then nil else glyph,
        score = score,
      })
    end
  end

  add(flatpak.ALL, noctalia.tr("apps.update_all_apps"), text.apps(apps), "apps", nil)

  for _, app in apps.list do
    local icon = if app.icon ~= "" then app.icon else nil
    add(app.ref, noctalia.tr("apps.update_one", { name = app.name }), app.size, "package", icon)
  end

  return list
end

-- Nobody checks whether a container has something to do, so they come last.
local function containerResults(wanted: string): { LauncherResult }
  local list: { LauncherResult } = {}

  for _, current in client.containers() do
    local subsystem = current.subsystem
    local title = if subsystem
      then noctalia.tr("apps.update_one", { name = subsystem.name })
      else noctalia.tr("container.update_all")
    local score = if wanted == "" then CONTAINER_SCORE - #list * ORDER_WEIGHT else noctalia.fuzzyScore(wanted, title)

    if score and not current.isUpdating then
      table.insert(list, {
        id = current.id,
        title = title,
        subtitle = text.containerDetail(current),
        glyph = if subsystem then "stack-2" else "terminal-2",
        score = score,
      })
    end
  end

  return list
end

local function results(typed: string): { LauncherResult }
  local current = client.snapshot()

  if current == nil then
    return { { id = STATUS, title = noctalia.tr("title"), subtitle = noctalia.tr("starting"), glyph = "versions" } }
  end

  local wanted = noctalia.string.trim(typed)
  local list = if wanted == "" then { statusResult(current) } else {}

  for position, action in if current.isRestarting then {} else actions.list(current.phase) do
    local title = text.action(action, current.phase)
    local score = if wanted == "" then STATUS_SCORE - position else noctalia.fuzzyScore(wanted, title)

    if score then
      table.insert(list, {
        id = action,
        title = title,
        subtitle = noctalia.tr(`action_detail.{action}`),
        glyph = text.actionGlyph(action),
        score = score,
      })
    end
  end

  local apps = appResults(wanted)
  table.move(apps, 1, #apps, #list + 1, list)

  local containers = containerResults(wanted)
  table.move(containers, 1, #containers, #list + 1, list)

  return list
end

function onQuery(typed: string)
  launcher.setResults(typed, results(typed))
end

function onActivate(id: string)
  if id == STATUS then
    client.openPanel()
    return
  end

  if container.isContainer(id) then
    client.update({ id })
    return
  end

  if string.sub(id, 1, #APP_PREFIX) == APP_PREFIX then
    client.send("update_app", string.sub(id, #APP_PREFIX + 1))
    return
  end

  local confirmation = actions.confirmation(id :: any)

  if confirmation then
    client.openPanel(confirmation)
  else
    client.send(id)
  end
end
