--!strict
-- Keys in noctalia.state. A panel writes its id to PANEL_OPEN and, through lib/client.luau, COMMAND. The service writes the rest.

return table.freeze({
  PANEL_PREFIX = "8-six/monitor:",

  SNAPSHOT = "service.snapshot",
  HISTORY = "service.history",
  PROCESSES = "service.processes",
  ICONS = "service.icons",
  COMMAND = "service.command",
  PANEL_OPEN = "panel.open",
})
