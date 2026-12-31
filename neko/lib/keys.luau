--!strict
-- Keys in noctalia.state. The service writes ROOM, the panel writes PANEL_OPEN, and any entry may write COMMAND through
-- lib/client.luau. No password goes in there: every plugin can read it.

return table.freeze({
  PANEL_ID = "8-six/neko:panel",

  ROOM = "service.room", -- a Room of lib/room.luau
  COMMAND = "service.command", -- { op, value?, t }
  PANEL_OPEN = "panel.open",
})
