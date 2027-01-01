--!strict

local testing = require("../../.tools/testing.luau")

local network = require("../lib/network.luau")

local NEVER = "0001-01-01T00:00:00Z"

local function peer(id: string, changes: { [string]: any }): { [string]: any }
  local raw: { [string]: any } = {
    ID = id,
    HostName = "localhost",
    DNSName = `{id}.example.ts.net.`,
    OS = "linux",
    TailscaleIPs = { "fd7a::1", "100.64.0.2" },
    Relay = "gru",
    LastSeen = NEVER,
    Online = true,
    RxBytes = 100,
    TxBytes = 10,
  }

  for name, value in changes do
    raw[name] = value
  end

  return raw
end

local function status(peers: { [string]: any }): { [string]: any }
  return { BackendState = "Running", CurrentTailnet = { Name = "example" }, Peer = peers }
end

local function first(changes: { [string]: any }): network.Device
  return network.of(status({ a = peer("nas", changes) })).devices[1]
end

testing.check("a device has the name of its DNS name", first({}).name, "nas")
testing.check("the address is the IPv4 one", first({}).address, "100.64.0.2")
testing.check("a device without traffic is idle, whatever its home relay", first({}).path, "idle")
testing.check(
  "an address in use is a direct path",
  first({ Active = true, CurAddr = "203.0.113.9:41641" }).path,
  "direct"
)
testing.check("traffic without an address goes by a relay", first({ Active = true, CurAddr = "" }).path, "relay")
testing.check("a device that is on has no last time", first({}).lastSeen, nil)
testing.check("the last time is in seconds", first({ LastSeen = "2026-01-02T03:04:05.6Z" }).lastSeen, 1767323045)
testing.check(
  "the routes of an exit node are not networks behind it",
  first({ PrimaryRoutes = { "0.0.0.0/0", "::/0", "192.168.1.0/24" } }).routes,
  { "192.168.1.0/24" }
)

local found = network.of(status({
  a = peer("tv", { Online = false }),
  b = peer("vps", { ExitNodeOption = true, ExitNode = true }),
  c = peer("nas", {}),
  d = peer("se-got", { ExitNodeOption = true, Location = { City = "Gothenburg", Country = "Sweden" } }),
}))
local names: { string } = {}

for i, device in found.devices do
  names[i] = device.name
end

testing.check("devices that answer come first, and those of a provider are left out", names, { "nas", "vps", "tv" })
testing.check("a provider's exit node can be chosen", #found.exits, 2)
testing.check("the exit node in use is found", (network.exit(found) :: network.Device).name, "vps")
testing.check("an unknown state is still starting", network.of({ BackendState = "New" }).state, "starting")
testing.check("only an https address is opened", network.of({ AuthURL = "file:///etc/passwd" }).loginUrl, nil)
testing.check(
  "a warning of a network that is off is no problem",
  network.of({ BackendState = "Stopped", Health = { "off" } }).health,
  {}
)

testing.check(
  "a ping through a relay names it",
  network.ping("pong from nas (100.64.0.2) via DERP(gru) in 31ms"),
  { milliseconds = 31, relay = "gru", isRunning = false }
)
testing.check(
  "a direct ping has no relay",
  network.ping("pong from nas (100.64.0.2) via 203.0.113.9:41641 in 4.5ms"),
  { milliseconds = 4.5, isRunning = false }
)
testing.check("no pong is no time", network.ping('ping "100.64.0.2" timed out').milliseconds, nil)
testing.check(
  "a refusal for lack of the operator is told apart",
  network.problem("Access denied: prefs write access denied\n\nUse 'sudo tailscale set'").cause,
  "denied"
)

local earlier = network.of(status({ a = peer("nas", {}), b = peer("tv", { RxBytes = 900 }) }))
local later = network.of(status({ a = peer("nas", { RxBytes = 300, TxBytes = 30 }), b = peer("tv", {}) }))
network.measure(later, earlier, 2)
testing.check("the speed of a device is of both ways", later.devices[1].speed, 110)
testing.check("a counter that starts again is no speed", later.devices[2].speed, 0)
testing.check("the network has the speed of all devices", { later.received, later.sent }, { 100, 10 })
testing.check("the history grows by one sample", later.receivedHistory, { 100 })

local soon = network.of(status({ a = peer("nas", { RxBytes = 310 }) }))
network.carry(soon, later)
testing.check("a state that came too soon keeps the speed", { soon.devices[1].speed, soon.received }, { 110, 100 })
testing.check("and the counters it is from", soon.devices[1].received, 300)

earlier.receivedHistory = table.create(40, 1)
later = network.of(status({}))
network.measure(later, earlier, 1)
testing.check("the history keeps its length", { #later.receivedHistory, later.receivedHistory[40] }, { 40, 0 })

testing.check("a device is found by part of its name", #network.matching(found.devices, "NA"), 1)
testing.check("a dot is not a pattern", #network.matching(found.devices, "n.s"), 0)
testing.check("no letters find all devices", #network.matching(found.devices, ""), 3)

local function joined(devices: { network.Device }): string
  local parts: { string } = {}

  for i, device in devices do
    parts[i] = device.name
  end

  return table.concat(parts, " ")
end

local four = network.of(status({
  a = peer("a", {}),
  b = peer("b", {}),
  c = peer("c", { Online = false }),
  d = peer("d", { Online = false }),
})).devices
testing.check("the first devices", joined(network.first(four, {}, 3, true)), "a b c")
testing.check("without those that are offline", joined(network.first(four, {}, 4, false)), "a b")
testing.check(
  "a pinned one comes first, offline too",
  joined(network.first(four, { "D", "b", "x" }, 3, false)),
  "d b a"
)
testing.check("none at all", joined(network.first(four, { "a" }, 0, true)), "")

local function through(isOnline: boolean, id: string): network.Network
  return network.of(status({ a = peer(id, { ExitNode = true, ExitNodeOption = true, Online = isOnline }) }))
end

testing.check("an exit node that went offline", network.loss(through(false, "a"), through(true, "a")), "exit")
testing.check("is told once", network.loss(through(false, "a"), through(false, "a")), nil)
testing.check("one chosen while offline is no loss", network.loss(through(false, "b"), through(true, "a")), nil)
testing.check("a login that ended", network.loss(network.empty("login"), through(true, "a")), "login")
testing.check("a first login is no loss", network.loss(network.empty("login"), network.empty("starting")), nil)

testing.check("a device that takes files", first({ TaildropTarget = 1 }).takesFiles, true)
testing.check("a device of somebody else does not", first({ TaildropTarget = 9 }).takesFiles, false)

local accounts = network.accounts({
  { id = "a1", account = "ana@example.com", tailnet = "example.com", selected = true },
  { id = "b2", nickname = "work", account = "" },
  { account = "without an id" },
})
testing.check("the accounts that have an id", #accounts, 2)
testing.check("the account in use", accounts[1].isSelected, true)
testing.check("an account without a name has its nickname", accounts[2].name, "work")
testing.check("no accounts without an answer", network.accounts(nil), {})

local refusal = "Access denied: prefs write access denied\n\nUse 'sudo tailscale down'."
testing.check("a warning is no reason", network.problem("Warning: netfilter=off; x\n\nno network\n").line, "no network")
testing.check("a refusal is one to allow", network.problem(refusal).cause, "denied")
testing.check("so is that of an account", network.problem("Failed to switch: Access denied").cause, "denied")
testing.check("another problem has its first line", network.problem("\nno such host\nmore").line, "no such host")

local newer = network.of(status({}))
local older = network.of(status({}))
older.busy, older.accounts, older.hidesAccounts = "up", accounts, true
network.keep(newer, older)
testing.check("a new state keeps the work under way", newer.busy, "up")
testing.check("a new state keeps the accounts", #newer.accounts, 2)
testing.check("a new state keeps that they are hidden", newer.hidesAccounts, true)

testing.finish()
