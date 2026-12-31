--!strict
-- Keys in noctalia.state. The service writes SESSION and FLOWS, each panel its own of `open`, and any entry may write
-- COMMAND through lib/client.luau. Headers, bodies and cookies never go in there: they are in files that only the user
-- can read.

local PLUGIN = "8-six/devtools"

local M = {
  PANEL_ID = `{PLUGIN}:panel`,

  SESSION = "service.session", -- a Session of lib/session.luau
  FLOWS = "service.flows", -- { Flow } of lib/flows.luau, the oldest first
  COMMAND = "service.command", -- { op, value?, t }
  HANDED = "client.handed", -- when a request was left in files.HANDED for the HTTP client

  WINDOWS = table.freeze({ "traffic", "client", "host", "converter", "proxies", "ports", "containers" }),
}

-- The panel of a page that has a window.
function M.window(page: string): string
  return `{PLUGIN}:{page}`
end

-- Whether the window of a page is there, or the panel, which starts at the page "home".
function M.open(page: string): string
  return `open.{page}`
end

return table.freeze(M)
