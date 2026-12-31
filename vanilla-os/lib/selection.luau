--!strict
-- Which updates the user wants. The system and the apps are in from the start. The containers are not, since nobody
-- knows whether they have something new.

local actions = require("./actions.luau")
local container = require("./container.luau")
local flatpak = require("./flatpak.luau")
local snapshot = require("./snapshot.luau")

-- By id: SYSTEM, the ref of an app or the id of a container. What the user has not touched is not there.
export type Choices = { [string]: boolean? }

local M = { SYSTEM = "system" }

function M.hasSystem(phase: snapshot.Phase): boolean
  return actions.has(phase, "update")
end

-- What can start now, by id.
function M.ids(phase: snapshot.Phase, apps: flatpak.Apps?, containers: { container.Container }): { string }
  local ids: { string } = {}

  if M.hasSystem(phase) then
    table.insert(ids, M.SYSTEM)
  end

  if apps and apps.updating == nil then
    for _, app in apps.list do
      table.insert(ids, app.ref)
    end
  end

  for _, current in containers do
    if not current.isUpdating then
      table.insert(ids, current.id)
    end
  end

  return ids
end

function M.isChecked(choices: Choices, id: string): boolean
  local choice = choices[id]

  return if choice == nil then not container.isContainer(id) else choice
end

function M.checked(ids: { string }, choices: Choices): { string }
  local checked: { string } = {}

  for _, id in ids do
    if M.isChecked(choices, id) then
      table.insert(checked, id)
    end
  end

  return checked
end

function M.with(choices: Choices, ids: { string }, isChecked: boolean): Choices
  local changed = table.clone(choices)

  for _, id in ids do
    changed[id] = isChecked
  end

  return changed
end

return table.freeze(M)
