--!strict
-- Keys in noctalia.state. The service writes SESSION and FLOWS, each panel its own OPEN, and any entry may write COMMAND
-- through lib/client.luau. Headers, bodies and cookies never go in there: they are in files that only the user can read.

return table.freeze({
  PANEL_ID = "8-six/devtools:panel",
  PINNED_ID = "8-six/devtools:pinned",

  SESSION = "service.session", -- a Session of lib/session.luau
  FLOWS = "service.flows", -- { Flow } of lib/flows.luau, the oldest first
  COMMAND = "service.command", -- { op, value?, t }
  PANEL_OPEN = "panel.open",
  PINNED_OPEN = "pinned.open",
})
