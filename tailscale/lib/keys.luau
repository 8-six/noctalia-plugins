--!strict
-- Keys in noctalia.state. The service writes NETWORK, the panel writes PANEL_OPEN, and any entry may write COMMAND
-- through lib/client.luau.

return table.freeze({
  PANEL_ID = "8-six/tailscale:panel",

  NETWORK = "service.network", -- a Network of lib/network.luau
  COMMAND = "service.command", -- { op, value?, t }
  PANEL_OPEN = "panel.open",
})
