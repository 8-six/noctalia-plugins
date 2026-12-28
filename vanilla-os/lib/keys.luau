--!strict
-- Keys in noctalia.state. The service writes SNAPSHOT, APPS and CONTAINER, the panel writes PANEL_OPEN, and any entry may
-- write the other two through lib/client.luau.

return table.freeze({
  PANEL_ID = "8-six/vanilla-os:panel",

  SNAPSHOT = "service.snapshot",
  APPS = "service.apps", -- nil without Flatpak
  CONTAINER = "service.container", -- nil without VSO's container
  COMMAND = "service.command", -- { op, value?, ids?, t }
  PANEL_OPEN = "panel.open",
  PANEL_VIEW = "panel.view", -- { view, t }: the confirmation the panel should show
})
