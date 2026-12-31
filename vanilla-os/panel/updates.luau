--!strict
-- The card with everything that can be updated, and the one button that updates what is checked.

local checklist = require("./checklist.luau")
local flatpak = require("../lib/flatpak.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local motion = require("./motion.luau")
local selection = require("../lib/selection.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local title = require("./title.luau")

export type Handlers = {
  check: () -> (), -- for updates
  choose: (ids: { string }, isChecked: boolean) -> (),
  update: (ids: { string }) -> (),
}

-- What the card is about when it lists no update.
local RESTING: { [snapshot.Phase]: string? } = { current = "updates.none", unknown = "phase.unknown" }

local LINK_RADIUS = 5

local M = {}

function M.heading(data: checklist.Data): string
  local phase = data.current.phase
  local count = if data.apps then #data.apps.list else 0

  if selection.hasSystem(phase) then
    return noctalia.trp("updates.count", count + 1)
  elseif count > 0 then
    return noctalia.trp("apps.count", count)
  end

  local hasCheckFailed = data.current.hasCheckFailed or (data.apps ~= nil and data.apps.hasCheckFailed)

  -- The apps have a check of their own, and until it answers nobody knows whether all is up to date.
  if data.apps and data.apps.isChecking then
    return noctalia.tr("updates.checking")
  elseif hasCheckFailed or (data.apps ~= nil and not data.apps.hasChecked) then
    return noctalia.tr("updates.title")
  end

  return noctalia.tr(RESTING[phase] or "updates.title")
end

-- Checks all, or none when all are.
function M.all(ids: { string }, choices: selection.Choices, choose: ({ string }, boolean) -> ()): UiNode
  local isAll = #selection.checked(ids, choices) == #ids

  local node = ui.row({
    key = "all",
    paddingH = style.GAP.icon,
    radius = style.softened(LINK_RADIUS),
    onClick = function()
      choose(ids, not isAll)
    end,
  }, {
    label.quiet(noctalia.tr(if isAll then "updates.uncheck_all" else "updates.check_all"), {
      key = "words",
      color = style.color("primary"),
    }),
  })

  return lit.on("all", node)
end

-- What went wrong with the apps, which have no line of their own to say it.
local function problem(apps: flatpak.Apps?, width: number): UiNode?
  if apps == nil or apps.updating then
    return nil
  end

  local key = if flatpak.hasFailed(apps) then "apps.failed" elseif apps.hasCheckFailed then "apps.not_checked" else nil

  return if key
    then label.quiet(noctalia.tr(key), { key = "problem", color = "error", maxWidth = width, maxLines = 2 })
    else nil
end

-- Whether there is an update to check, other than the containers, of which nobody knows.
local function canChoose(data: checklist.Data): boolean
  local apps = data.apps

  return selection.hasSystem(data.current.phase) or (apps ~= nil and apps.updating == nil and #apps.list > 0)
end

local function button(
  data: checklist.Data,
  checked: { string },
  isFirst: boolean,
  state: motion.Motion,
  handlers: Handlers
): UiNode?
  local current = data.current
  local mustLook = #checked == 0 and current.phase == "unknown"

  if #checked == 0 and not mustLook and not canChoose(data) then
    return nil
  end

  local unchecked = if mustLook then "action.check" else "updates.nothing"

  return ui.button({
    key = "main",
    text = if #checked > 0 then noctalia.trp("updates.update", #checked) else noctalia.tr(unchecked),
    glyph = if mustLook then "refresh" else "download",
    fontSize = style.TYPE.caption,
    variant = if isFirst then "primary" else "outline",
    controlSize = "sm",
    contentAlign = "center",
    enabled = not current.isRestarting and (if mustLook then not current.isChecking else #checked > 0),
    onClick = function()
      if not motion.takesClicks(state) then
        return
      elseif mustLook then
        handlers.check()
      else
        handlers.update(checked)
      end
    end,
  })
end

-- `isFirst` when no card above it has the button that matters.
function M.draw(
  data: checklist.Data,
  choices: selection.Choices,
  isFirst: boolean,
  hasQuestion: boolean,
  maxRows: number,
  state: motion.Motion,
  width: number,
  handlers: Handlers
): UiNode?
  local count = checklist.count(data)

  if count == 0 and RESTING[data.current.phase] == nil then
    return nil
  end

  local room = style.inside(width)
  local ids = selection.ids(data.current.phase, data.apps, data.containers)
  local children = {
    title.draw(M.heading(data), if #ids > 1 then { M.all(ids, choices, handlers.choose) } else nil),
  }
  local trouble = problem(data.apps, room)

  if trouble then
    table.insert(children, trouble)
  end

  if count > 0 then
    local function onCheck(id: string, isChecked: boolean)
      handlers.choose({ id }, isChecked)
    end

    table.insert(children, checklist.draw(checklist.rows(data), choices, state, room, maxRows, onCheck))
  end

  -- A question has its own buttons, in the band.
  local main = if hasQuestion then nil else button(data, selection.checked(ids, choices), isFirst, state, handlers)

  if main then
    table.insert(children, main)
  end

  return style.card({ key = "updates" }, children)
end

return table.freeze(M)
