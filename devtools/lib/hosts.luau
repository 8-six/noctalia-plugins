--!strict
-- What a look at a host found, put together from the lines of bridge/host.py.

export type Record = { kind: string, value: string }
export type Names = { records: { Record }, server: string, ms: number }
export type Port = { number: number, isOpen: boolean, ms: number? }
export type Hop = { number: number, address: string, ms: number? }
export type Certificate = {
  name: string,
  names: { string },
  issuer: string,
  ends: number, -- seconds since 1970
  version: string,
  protocol: string,
  problem: string, -- why it is not trusted
}
export type Owner = { network: string, name: string, range: string, country: string }
export type Answer = { server: string, addresses: { string } }
export type Host = {
  name: string,
  port: number?,
  isBusy: boolean,
  address: string?,
  dns: Names?,
  ports: { Port },
  path: { hops: { Hop }, isWhole: boolean }?,
  certificate: Certificate?,
  owner: Owner?,
  compared: { Answer }?,
  pings: { number }, -- in milliseconds
  sent: number,
  way: string, -- of the pings: "icmp" or "tcp"
  problem: string?,
}

local DAY = 86400000

local M = {}

function M.new(name: string, port: number?): Host
  return { name = name, port = port, isBusy = true, ports = {}, pings = {}, sent = 0, way = "" }
end

-- The name and the port, from an address of any kind. nil when there is none.
function M.target(typed: string): (string?, number?)
  local text = string.gsub(noctalia.string.trim(typed), "^%a[%w+.-]*://", "")
  local place = string.match(string.gsub(text, "^[^/@]*@", ""), "^[^/?#]*") or ""
  local inside, after = string.match(place, "^%[([%x:%.]+)%]:?(%d*)$")

  if inside then
    return inside, tonumber(after)
  elseif string.find(place, "^%x*:%x*:[%x:%.]*$") then
    return place, nil
  end

  local name, port = string.match(place, "^([^:%s%-][^:%s]*):?(%d*)$")

  return name, tonumber(port)
end

-- The fields of a message that take the place of what was there.
local WHOLE = { "address", "dns", "ports", "path", "certificate", "owner", "compared", "problem" }

function M.merge(host: Host, message: any)
  if type(message) ~= "table" then
    return
  end

  for _, field in WHOLE do
    if message[field] ~= nil then
      (host :: any)[field] = message[field]
    end
  end

  local ping = message.ping

  if type(ping) == "table" then
    host.sent += 1
    host.way = tostring(ping.by)

    if not ping.lost then
      table.insert(host.pings, tonumber(ping.ms) or 0)
    end
  end
end

-- The usual time, which one slow answer does not move.
function M.median(pings: { number }): number?
  local sorted = table.clone(pings)
  table.sort(sorted)

  return sorted[(#sorted + 1) // 2]
end

function M.loss(host: Host): number
  return if host.sent == 0 then 0 else math.round((host.sent - #host.pings) / host.sent * 100)
end

-- From 0 to 1, for a line that touches neither end.
function M.curve(pings: { number }): { number }
  local least, most = math.huge, 0

  for _, ping in pings do
    least, most = math.min(least, ping), math.max(most, ping)
  end

  local spread = math.max(most - least, most * 0.2, 1)
  local values: { number } = {}

  for i, ping in pings do
    values[i] = 0.15 + 0.7 * (ping - least) / spread
  end

  return values
end

-- How many days a certificate still counts. Negative once it is over.
function M.days(certificate: Certificate, now: number): number
  return (certificate.ends * 1000 - now) // DAY
end

-- Whether every server gave an address that the first one gave too. Large sites answer with different ones.
function M.agrees(answers: { Answer }, answer: Answer): boolean
  local first = answers[1].addresses

  for _, address in answer.addresses do
    if table.find(first, address) then
      return true
    end
  end

  return #first == 0 and #answer.addresses == 0
end

return table.freeze(M)
