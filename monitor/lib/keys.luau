--!strict
-- Keys in noctalia.state. A panel writes its id to PANEL_OPEN and the moment that another disk was chosen to DISK. Through
-- lib/client.luau, a panel writes COMMAND, the launcher ASKED, and the launcher and the notifications FOCUS. The service
-- writes the rest.

return table.freeze({
  PANEL_PREFIX = "8-six/monitor:",

  SNAPSHOT = "service.snapshot",
  HISTORY = "service.history",
  PROCESSES = "service.processes",
  ICONS = "service.icons",
  COMMAND = "service.command",
  ASKED = "launcher.asked",
  FOCUS = "panel.focus",
  DISK = "panel.disk",
  PANEL_OPEN = "panel.open",
})
