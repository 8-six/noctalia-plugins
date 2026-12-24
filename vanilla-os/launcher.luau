--!strict
-- [[launcher_provider]] "vos": the state of the system, and what can be done about it.

local actions = require("./lib/actions.luau")
local client = require("./lib/client.luau")
local snapshot = require("./lib/snapshot.luau")
local text = require("./ui/text.luau")

local STATUS = "status"
local STATUS_SCORE = 100

local function statusResult(current: snapshot.Snapshot): LauncherResult
  return {
    id = STATUS,
    title = text.title(current.phase),
    subtitle = text.lastCheck(current),
    glyph = text.look(current.phase).glyph,
    score = STATUS_SCORE,
  }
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

  local confirmation = actions.confirmation(id :: any)

  if confirmation then
    client.openPanel(confirmation)
  else
    client.send(id)
  end
end
