--!strict
-- Keys in noctalia.state. The service writes SNAPSHOT, APPS and CONTAINERS, the panel writes PANEL_OPEN, and any entry
-- may write the other two through lib/client.luau.

local progress = require("./progress.luau")

-- `logs` are by the id of a container, or "apps".
export type Progress = { system: progress.System?, logs: { [string]: { string }? } }

return table.freeze({
  PANEL_ID = "8-six/vanilla-os:panel",

  SNAPSHOT = "service.snapshot",
  APPS = "service.apps", -- nil without Flatpak
  CONTAINERS = "service.containers",
  PROGRESS = "service.progress", -- a Progress, only while the panel is open
  CHANGES = "service.changes", -- a list of lib/changes.luau
  COMMAND = "service.command", -- { op, value?, ids?, t }
  PANEL_OPEN = "panel.open",
  PANEL_VIEW = "panel.view", -- { view, t }: the confirmation the panel should show
})
