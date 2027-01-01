--!strict
-- Keys in noctalia.state. The service writes STATE, the panel writes PANEL_OPEN, and any entry may ask for a REFRESH.

return table.freeze({
  PANEL_ID = "8-six/claude-usage:panel",

  STATE = "service.state", -- a State of lib/account.luau
  REFRESH = "service.refresh", -- the time it was asked for
  PANEL_OPEN = "panel.open",
})
