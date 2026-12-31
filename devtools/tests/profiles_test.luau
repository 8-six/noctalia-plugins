--!strict

local browsers = require("../lib/browsers.luau")
local profiles = require("../lib/profiles.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function opening(changed: { [string]: any }): browsers.Opening
  local base: any = { folder = "/d/p1", proxy = "", language = "", flags = "", isContinued = false }

  for field, value in changed do
    base[field] = value
  end

  return base
end

local function has(list: { string }, word: string): boolean
  return table.find(list, word) ~= nil
end

local captured = browsers.arguments(
  "chromium",
  opening({ proxy = "http://127.0.0.1:18802", key = "abc=", flags = "--mute-audio 'a b'" })
)
check("Chromium has a folder of its own", captured[1], "--user-data-dir=/d/p1/data")
check("Chromium trusts only this authority", has(captured, "--ignore-certificate-errors-spki-list=abc="), true)
check("the servers of this computer are captured too", has(captured, "--proxy-bypass-list=<-loopback>"), true)
check("the flags of the user come last", captured[#captured], "a b")
check("a clean one does not restore tabs", has(captured, "--restore-last-session"), false)
check("without a capture nothing is trusted", #browsers.arguments("chromium", opening({})), 3)

local preferences = browsers.preferences(opening({ proxy = "socks5://203.0.113.7:1080", language = 'pt"BR' }))
check(
  "Firefox takes a SOCKS proxy",
  string.find(preferences, 'user_pref("network.proxy.socks_port", 1080);', 1, true) ~= nil,
  true
)
check("a quote does not end a preference", string.find(preferences, [["pt\"BR"]], 1, true) ~= nil, true)
check("a stealth Firefox is one", browsers.familyOf("/opt/camoufox/camoufox-bin"), "firefox")
check("an unknown program is taken for Chromium", browsers.familyOf("/opt/firefox/thorium"), "chromium")

check("a proxy with a login", browsers.proxy("http://user:p:w@203.0.113.7:8080"), {
  scheme = "http",
  host = "203.0.113.7",
  port = "8080",
  user = "user",
  password = "p:w",
})
check("the login is not shown", browsers.proxyName("http://user:made-up@203.0.113.7:8080"), "203.0.113.7:8080")
check("an address without a port is no proxy", browsers.proxy("203.0.113.7"), nil)

local list: { profiles.Profile } = {}
table.insert(list, profiles.new(list, "firefox", true))
table.insert(list, profiles.new(list, "firefox", true))
check("names do not repeat", { list[1].name, list[2].name }, { "firefox", "firefox-2" })
check("ids do not repeat", { list[1].id, list[2].id }, { "p1", "p2" })
check("ports do not repeat", { list[1].slot, list[2].slot }, { 2, 3 })

list[2].isKept = true
check("a browser that opened is seen", profiles.reconcile(list, { p1 = true, p2 = true }, false, 1), true)
check("nothing new is no change", profiles.reconcile(list, { p1 = true, p2 = true }, false, 2), false)
profiles.reconcile(list, {}, false, 3)
check("one that closes is asked about", list[1].state, "asking")
check("one that was kept is not", list[2].state, "closed")
list[1].state = "open"
profiles.reconcile(list, {}, true, 4)
check("one that was open before a restart can go on", list[1].state, "interrupted")

local broken = profiles.new({}, "custom", true)
broken.binary, broken.proxy = "/opt/x", "socks5://203.0.113.7:1080"
check("a capture does not go through SOCKS", profiles.mistake(broken), "socks")
broken.isCaptured = false
check("a browser alone does", profiles.mistake(broken), nil)
broken.binary = "x"
check("a program needs its full path", profiles.mistake(broken), "binary")
check("an id that leaves the folder is refused", profiles.restored({ id = "../x" }), nil)
check(
  "the password is not public",
  profiles.public(profiles.restored({ id = "p1", proxy = "http://u:made-up@203.0.113.7:1" }) :: profiles.Profile).proxy,
  "203.0.113.7:1"
)

testing.finish()
