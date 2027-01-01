--!strict
-- Keys in noctalia.state. The service writes STATE, the panel writes PANEL_OPEN, and any entry may write COMMAND
-- through lib/client.luau.

return table.freeze({
  PANEL_ID = "8-six/ssh-keys:panel",

  STATE = "service.state", -- a State of lib/client.luau
  COMMAND = "service.command", -- { op, value?, t }
  PANEL_OPEN = "panel.open",
})
