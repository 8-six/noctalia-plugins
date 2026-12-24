--!strict
-- Keys in noctalia.state. The service writes SNAPSHOT, the panel writes PANEL_OPEN, and any entry may write COMMAND
-- through lib/client.luau.

return table.freeze({
  PANEL_ID = "8-six/headphones:panel",

  SNAPSHOT = "service.snapshot",
  COMMAND = "service.command",
  PANEL_OPEN = "panel.open",
})
