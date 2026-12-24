--!strict
-- Grafana links, parsed for the importer and built for "Open in Grafana".
--   http://host[/subpath]/d/<uid>[/<slug>]?from=..&to=..&var-x=..&viewPanel=panel-49
--   http://host/d-solo/<uid>/<slug>?panelId=2

local util = require("./util.luau")

export type Link = {
  base: string, -- becomes the connection URL, subpath included
  uid: string,
  slug: string?,
  panelId: number?,
  from: string?,
  to: string?,
  timezone: string?,
  refresh: string?,
  orgId: number?,
  vars: { [string]: { string }? },
  varOrder: { string },
  isSolo: boolean,
}

type Target = {
  base: string,
  uid: string,
  slug: string?,
  panelId: number?,
  from: string?,
  to: string?,
  vars: { [string]: { string }? }?,
}

type Path = { prefix: string, isSolo: boolean, uid: string, slug: string? }

local VAR_PREFIX = "var-"
local PANEL_KEYS: { [string]: boolean } = { viewPanel = true, editPanel = true, panelId = true }

local M = {}

local function decode(text: string): string
  local spaced = string.gsub(text, "+", " ")

  return (
    string.gsub(spaced, "%%(%x%x)", function(hex: string): string
      return string.char(tonumber(hex, 16) :: number)
    end)
  )
end

-- viewPanel is "49" in old links and "panel-49" since Grafana 11.
local function panelNumber(value: string): number?
  return tonumber(string.match(value, "^panel%-(%d+)$") or string.match(value, "^(%d+)$"))
end

local function addVar(link: Link, name: string, value: string)
  if name == "" then
    return
  end

  local values = link.vars[name] or {}
  table.insert(values, value)

  if link.vars[name] == nil then
    link.vars[name] = values
    table.insert(link.varOrder, name)
  end
end

local function readParam(link: Link, key: string, value: string)
  if string.sub(key, 1, #VAR_PREFIX) == VAR_PREFIX then
    addVar(link, string.sub(key, #VAR_PREFIX + 1), value)
  elseif PANEL_KEYS[key] then
    link.panelId = panelNumber(value) or link.panelId
  elseif key == "from" then
    link.from = value
  elseif key == "to" then
    link.to = value
  elseif key == "timezone" or key == "tz" then
    link.timezone = value
  elseif key == "refresh" then
    link.refresh = util.asText(value)
  elseif key == "orgId" then
    link.orgId = tonumber(value)
  end
end

-- Finds /d/ or /d-solo/; whatever comes before it is the subpath.
local function splitPath(path: string): (Path?, string?)
  for _, kind in { "d%-solo", "d" } do
    local prefix, uid, rest = string.match(path, `^(.-)/{kind}/([^/]+)(.*)$`)

    if prefix and uid and rest then
      local slug = string.match(rest, "^/([^/]+)")
      return {
        prefix = prefix,
        isSolo = kind ~= "d",
        uid = decode(uid),
        slug = if slug then decode(slug) else nil,
      },
        nil
    end
  end

  local isLegacy = string.find(path, "/dashboard/db/", 1, true) ~= nil

  return nil, if isLegacy then "legacy_slug" else "not_dashboard"
end

function M.parse(raw: string): (Link?, string?)
  local url = string.gsub(util.trim(raw), "#.*$", "")
  local scheme, rest = string.match(url, "^(https?)://(.+)$")

  if scheme == nil or rest == nil then
    return nil, "not_http"
  end

  local location, query = string.match(rest, "^([^%?]*)%??(.*)$")
  local host, hostPath = string.match(location or "", "^([^/]+)(.*)$")

  if host == nil then
    return nil, "no_host"
  end

  local path, err = splitPath(hostPath or "")

  if path == nil then
    return nil, err
  end

  local link: Link = {
    base = `{scheme}://{host}{path.prefix}`,
    uid = path.uid,
    slug = path.slug,
    vars = {},
    varOrder = {},
    isSolo = path.isSolo,
  }

  for pair in string.gmatch(query or "", "[^&]+") do
    local key, value = string.match(pair, "^([^=]*)=?(.*)$")
    readParam(link, decode(key or ""), decode(value or ""))
  end

  return link, nil
end

local function varParams(vars: { [string]: { string }? }): { string }
  local names, params = {}, {}

  for name in vars do
    table.insert(names, name)
  end

  table.sort(names)

  for _, name in names do
    for _, value in vars[name] or {} do
      table.insert(params, `var-{util.encodeUrl(name)}={util.encodeUrl(value)}`)
    end
  end

  return params
end

function M.build(target: Target): string
  local params = {}

  if target.from then
    table.insert(params, `from={util.encodeUrl(target.from)}`)
  end

  if target.to then
    table.insert(params, `to={util.encodeUrl(target.to)}`)
  end

  for _, param in varParams(target.vars or {}) do
    table.insert(params, param)
  end

  if target.panelId then
    table.insert(params, `viewPanel=panel-{target.panelId}`)
  end

  local slug = if target.slug then `/{util.encodeUrl(target.slug)}` else ""
  local url = `{target.base}/d/{util.encodeUrl(target.uid)}{slug}`

  return if #params > 0 then `{url}?{table.concat(params, "&")}` else url
end

-- A comparable form of a base URL: lowercase, no trailing slash, no default port.
function M.normalizeBase(raw: string): string
  local base = string.gsub(string.lower(util.trim(raw)), "/+$", "")
  base = string.gsub(base, "^(http://[^/:]+):80%f[/%z]", "%1")
  base = string.gsub(base, "^(https://[^/:]+):443%f[/%z]", "%1")

  return base
end

return table.freeze(M)
