--!strict
-- What the tailscale program says about this computer, and which of its addresses may lead to the room.

export type Node = { host: string, address: string }
export type Page = { host: string, port: number, target: string }

-- Why others cannot enter; `reason.*` of the translations.
export type Reason =
  "tailscale_missing"
  | "tailscale_off"
  | "tailscale_https"
  | "tailscale_interface"
  | "tailscale_access"
  | "tailscale_failed"
  | "tailscale_unwanted"
export type Conflict = "funnel" | "taken"

local FIREWALL_OPEN = 2 -- Tailscale accepts its traffic before ufw sees it

local M = {}

local function record(value: any): { [string]: any }
  return if type(value) == "table" then value else {}
end

-- From `tailscale status --json`.
function M.node(status: any): (Node?, Reason?)
  local own = record(status)

  if own.BackendState ~= "Running" then
    return nil, "tailscale_off"
  elseif next(record(own.CertDomains)) == nil then
    return nil, "tailscale_https"
  elseif own.TUN == false then
    return nil, "tailscale_interface"
  end

  local host = string.match(tostring(record(own.Self).DNSName), "^([%w%-%.]-)%.?$")

  for _, address in record(record(own.Self).TailscaleIPs) :: { any } do
    if host and host ~= "" and string.find(tostring(address), "^%d+%.%d+%.%d+%.%d+$") then
      return { host = host, address = address }, nil
    end
  end

  return nil, "tailscale_interface"
end

-- `serve` is what `tailscale serve status --json` says.
function M.leadsTo(serve: any, page: Page): boolean
  local site = record(record(record(serve).Web)[`{page.host}:{page.port}`])

  return record(record(site.Handlers)["/"]).Proxy == page.target
end

-- An address is free when nobody uses it, or when it leads to the room or to one from before.
function M.conflict(serve: any, page: Page, earlier: { Page }): Conflict?
  local own = record(serve)
  local address, port = `{page.host}:{page.port}`, tostring(page.port)

  if record(own.AllowFunnel)[address] then
    return "funnel"
  end

  -- One for each `tailscale serve` in a terminal.
  for _, session in record(own.Foreground) do
    if record(record(session).TCP)[port] then
      return "taken"
    end
  end

  local listener = record(own.TCP)[port]

  if listener == nil then
    return nil
  elseif record(listener).HTTPS ~= true then
    return "taken"
  end

  -- The port may have other paths, or a name of this computer from before.
  if record(record(record(own.Web)[address]).Handlers)["/"] == nil or M.leadsTo(serve, page) then
    return nil
  end

  for _, old in earlier do
    if M.leadsTo(serve, old) then
      return nil
    end
  end

  return "taken"
end

-- `preferences` is what `tailscale debug prefs` says, and `ufw` the file /etc/ufw/ufw.conf.
function M.isBlocked(preferences: any, ufw: string?): boolean
  local isActive = ufw ~= nil and string.find(`\n{ufw}`, "\n%s*ENABLED=[\"']?yes") ~= nil

  return isActive and record(preferences).NetfilterMode ~= FIREWALL_OPEN
end

return table.freeze(M)
