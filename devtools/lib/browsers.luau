--!strict
-- The browsers the plugin knows, and the arguments that open one with a profile of its own.

local words = require("./words.luau")

export type Family = "chromium" | "firefox"
export type Browser = { id: string, name: string, family: Family, commands: { string }, flatpak: string? }

export type Opening = {
  folder: string, -- of the profile
  proxy: string, -- an address, or "" for none
  key: string?, -- of the authority that captures; nil when nothing is captured
  language: string,
  flags: string,
  isContinued: boolean,
}

local BROWSERS: { Browser } = {
  {
    id = "chromium",
    name = "Chromium",
    family = "chromium",
    commands = { "chromium", "chromium-browser" },
    flatpak = "org.chromium.Chromium",
  },
  {
    id = "chrome",
    name = "Chrome",
    family = "chromium",
    commands = { "google-chrome-stable", "google-chrome" },
    flatpak = "com.google.Chrome",
  },
  { id = "firefox", name = "Firefox", family = "firefox", commands = { "firefox" }, flatpak = "org.mozilla.firefox" },
  { id = "camoufox", name = "Camoufox", family = "firefox", commands = { "camoufox" } },
  {
    id = "brave",
    name = "Brave",
    family = "chromium",
    commands = { "brave", "brave-browser" },
    flatpak = "com.brave.Browser",
  },
  {
    id = "edge",
    name = "Edge",
    family = "chromium",
    commands = { "microsoft-edge-stable", "microsoft-edge" },
    flatpak = "com.microsoft.Edge",
  },
  {
    id = "vivaldi",
    name = "Vivaldi",
    family = "chromium",
    commands = { "vivaldi-stable", "vivaldi" },
    flatpak = "com.vivaldi.Vivaldi",
  },
  {
    id = "librewolf",
    name = "LibreWolf",
    family = "firefox",
    commands = { "librewolf" },
    flatpak = "io.gitlab.librewolf-community",
  },
  {
    id = "zen",
    name = "Zen",
    family = "firefox",
    commands = { "zen-browser", "zen" },
    flatpak = "app.zen_browser.zen",
  },
}

local FIREFOX_LIKE = { "firefox", "camoufox", "librewolf", "zen", "waterfox", "floorp", "mullvad", "tor" }

local M = { ALL = table.freeze(BROWSERS), CUSTOM = "custom" }

function M.find(id: string?): Browser?
  for _, browser in BROWSERS do
    if browser.id == id then
      return browser
    end
  end

  return nil
end

-- A program that the plugin does not know takes the arguments of Chromium, unless its name says otherwise.
function M.familyOf(path: string): Family
  local name = string.lower(string.match(path, "[^/]+$") or "")

  for _, mark in FIREFOX_LIKE do
    if string.find(name, mark, 1, true) then
      return "firefox"
    end
  end

  return "chromium"
end

function M.data(folder: string): string
  return `{folder}/data`
end

function M.arguments(family: Family, opening: Opening): { string }
  local list: { string } = {}

  if family == "firefox" then
    list = { "--no-remote", "--profile", M.data(opening.folder) }
  else
    list = { `--user-data-dir={M.data(opening.folder)}`, "--no-first-run", "--no-default-browser-check" }

    if opening.proxy ~= "" then
      table.insert(list, `--proxy-server={M.proxyName(opening.proxy)}`)
      table.insert(list, "--proxy-bypass-list=<-loopback>") -- or this computer's own servers go around it
    end

    if opening.key then
      table.insert(list, `--ignore-certificate-errors-spki-list={opening.key}`)
    end

    if opening.language ~= "" then
      table.insert(list, `--lang={opening.language}`)
      table.insert(list, `--accept-lang={opening.language}`)
    end

    if opening.isContinued then
      table.insert(list, "--restore-last-session")
    end
  end

  local flags = words.split(opening.flags)

  return table.move(flags, 1, #flags, #list + 1, list)
end

export type Address = { scheme: string, host: string, port: string, user: string?, password: string? }

local function decoded(part: string): string
  return (string.gsub(part, "%%(%x%x)", function(pair)
    return string.char(tonumber(pair, 16) :: number)
  end))
end

local function login(credentials: string?, isEncoded: boolean): (string?, string?)
  if credentials == nil then
    return nil, nil
  end

  local user, password = string.match(credentials, "^([^:]*):?(.*)$")

  if isEncoded then
    return decoded(user or ""), decoded(password or "")
  end

  return user, password
end

-- nil when it is not the address of a proxy. What logs in is encoded in an address with a scheme, as in any link.
function M.proxy(address: string): Address?
  local scheme, rest = string.match(address, "^(%a[%w]*)://(.+)$")
  local credentials, place = string.match(rest or address, "^(.*)@([^@]+)$")
  local host, port = string.match(place or rest or address, "^([%w%.%-_]+):(%d+)/?$")

  if host == nil or port == nil then
    return nil
  end

  local user, password = login(credentials, scheme ~= nil)

  return {
    scheme = string.lower(scheme or "http"),
    host = host,
    port = port,
    user = user,
    password = password,
  }
end

-- Without what logs in, for everything that is shown.
function M.proxyName(address: string): string
  local found = M.proxy(address)

  if found == nil then
    return ""
  end

  return if found.scheme == "http" then `{found.host}:{found.port}` else `{found.scheme}://{found.host}:{found.port}`
end

local function preference(name: string, value: any): string
  local text = if type(value) == "string" then string.format("%q", value) else tostring(value)

  return `user_pref("{name}", {text});`
end

-- The user.js of a profile of Firefox.
function M.preferences(opening: Opening): string
  local proxy = M.proxy(opening.proxy)
  local lines = {
    preference("browser.shell.checkDefaultBrowser", false),
    preference("browser.aboutwelcome.enabled", false),
    preference("datareporting.policy.dataSubmissionEnabled", false),
    preference("browser.startup.page", if opening.isContinued then 3 else 0),
  }

  if opening.language ~= "" then
    table.insert(lines, preference("intl.accept_languages", opening.language))
  end

  if proxy == nil then
    table.insert(lines, preference("network.proxy.type", 0))
    return table.concat(lines, "\n") .. "\n"
  end

  local port = tonumber(proxy.port)
  table.insert(lines, preference("network.proxy.type", 1))
  table.insert(lines, preference("network.proxy.allow_hijacking_localhost", true))

  if string.find(proxy.scheme, "^socks") then
    table.insert(lines, preference("network.proxy.socks", proxy.host))
    table.insert(lines, preference("network.proxy.socks_port", port))
    table.insert(lines, preference("network.proxy.socks_version", if proxy.scheme == "socks4" then 4 else 5))
    table.insert(lines, preference("network.proxy.socks_remote_dns", true))
  else
    for _, kind in { "http", "ssl" } do
      table.insert(lines, preference(`network.proxy.{kind}`, proxy.host))
      table.insert(lines, preference(`network.proxy.{kind}_port`, port))
    end
  end

  return table.concat(lines, "\n") .. "\n"
end

return table.freeze(M)
