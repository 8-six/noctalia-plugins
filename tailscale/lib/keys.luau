--!strict
-- Keys in noctalia.state. The service writes NETWORK, the panel writes PANEL_OPEN, and any entry may write COMMAND
-- through lib/client.luau.

return table.freeze({
  PANEL_ID = "8-six/tailscale:panel",

  NETWORK = "service.network", -- a Network of lib/network.luau
  COMMAND = "service.command", -- { op, value?, path?, t }
  PANEL_OPEN = "panel.open",
  PANEL_VIEW = "panel.view", -- what the panel is to show, from the launcher
})
