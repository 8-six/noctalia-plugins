--!strict
-- The card with everything that can be updated, and the one button for what comes next.

local actions = require("../lib/actions.luau")
local appsList = require("./apps.luau")
local container = require("../lib/container.luau")
local containerLine = require("./container.luau")
local flatpak = require("../lib/flatpak.luau")
local line = require("./line.luau")
local motion = require("./motion.luau")
local snapshot = require("../lib/snapshot.luau")
local spinner = require("./spinner.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")

export type Data = { current: snapshot.Snapshot, apps: flatpak.Apps?, packages: container.Container? }
export type Handlers = {
  run: (actions.Action) -> (),
  updateApp: (string) -> (),
  updatePackages: () -> (),
  toggleList: () -> (),
}

local M = {}

local function system(
  current: snapshot.Snapshot,
  main: actions.Action?,
  state: motion.Motion,
  width: number,
  run: (actions.Action) -> ()
): UiNode
  local phase = current.phase
  local look = text.look(phase)
  local trailing: UiNode? = nil

  if snapshot.isBusy(phase) then
    trailing = spinner.draw(state)
  elseif phase == "current" or phase == "ready" then
    trailing = line.done()
  elseif phase == "available" and main == "update_all" then
    trailing = ui.button({
      key = "update",
      glyph = "download",
      variant = "ghost",
      controlSize = "sm",
      tooltip = noctalia.tr("system.update_one"),
      onClick = function()
        run("update")
      end,
    })
  end

  return line.draw({
    key = "system",
    glyph = look.glyph,
    color = style.color(look.color),
    title = noctalia.tr("system.title"),
    detail = noctalia.tr(`system.{phase}`),
    isError = phase == "failed",
    trailing = trailing,
  }, width)
end

local function mainButton(
  action: actions.Action,
  data: Data,
  canAct: boolean,
  state: motion.Motion,
  run: (actions.Action) -> ()
): UiNode
  local phase = data.current.phase
  local isWaiting = action == "check" and data.current.isChecking
  local isSpent = action == "update_all" and data.apps ~= nil and data.apps.updating ~= nil
  local isPossible = action == "update_all" or actions.has(phase, action)

  return ui.button({
    key = "main",
    text = text.action(action, phase),
    glyph = text.actionGlyph(action),
    -- In the previous version, the band has the button that matters.
    fontSize = style.TYPE.caption,
    variant = if action == "cancel" or phase == "previous" then "outline" else "primary",
    controlSize = "sm",
    contentAlign = "center",
    enabled = canAct and isPossible and not isWaiting and not isSpent,
    onClick = function()
      if motion.takesClicks(state) then
        run(action)
      end
    end,
  })
end

function M.draw(
  data: Data,
  hasQuestion: boolean,
  isListOpen: boolean,
  maxRows: number,
  state: motion.Motion,
  width: number,
  handlers: Handlers
): UiNode?
  local current, apps = data.current, data.apps
  local room = style.inside(width)
  local main = actions.main(current.phase, apps ~= nil and #apps.list > 0)
  local lines: { UiNode } = {}

  if current.phase ~= "unsupported" then
    table.insert(lines, system(current, main, state, room, handlers.run))
  end

  if apps then
    local node = appsList.line(apps, state, room, isListOpen, main ~= "update_all", handlers)

    if isListOpen and #apps.list > 0 then
      local list = appsList.list(apps, state, room, maxRows, handlers.updateApp)
      node = ui.column({ key = "apps", gap = style.SPACE.sm, align = "stretch" }, { node, list })
    end

    table.insert(lines, node)
  end

  local packages = containerLine.draw(data.packages, state, room, handlers.updatePackages)

  if packages then
    table.insert(lines, packages)
  end

  if #lines == 0 then
    return nil
  end

  local children = { title.draw(noctalia.tr("updates.title")), line.list(lines) }

  -- A question has its own buttons, in the band.
  if main and not hasQuestion then
    table.insert(children, mainButton(main, data, not current.isRestarting, state, handlers.run))
  end

  return style.card({ key = "updates" }, children)
end

return table.freeze(M)
