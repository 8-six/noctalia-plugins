--!strict
-- Keys in noctalia.state. A panel writes its id to PANEL_OPEN, the moment that
-- another disk was chosen to DISK and, through lib/client.luau, COMMAND. The service writes the rest.

return table.freeze({
  PANEL_PREFIX = "8-six/monitor:",

  SNAPSHOT = "service.snapshot",
  HISTORY = "service.history",
  PROCESSES = "service.processes",
  ICONS = "service.icons",
  COMMAND = "service.command",
  DISK = "panel.disk",
  PANEL_OPEN = "panel.open",
})
