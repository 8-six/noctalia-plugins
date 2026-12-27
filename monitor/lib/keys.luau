--!strict
-- Keys in noctalia.state. The panel writes PANEL_OPEN and, through lib/client.luau, COMMAND. The service writes the rest.

return table.freeze({
  SNAPSHOT = "service.snapshot",
  HISTORY = "service.history",
  PROCESSES = "service.processes",
  ICONS = "service.icons",
  COMMAND = "service.command",
  PANEL_OPEN = "panel.open",
})
