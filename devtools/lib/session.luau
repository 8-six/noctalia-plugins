--!strict
-- What the service publishes for the others to draw. It has no secret: a proxy shows without its password.

local computers = require("./computer.luau")
local containers = require("./containers.luau")
local hosts = require("./hosts.luau")
local live = require("./live.luau")
local proxies = require("./proxies.luau")

export type Way = "path" | "system" | "container" | "download"
export type Tool = {
  way: Way?, -- the one in use; nil when the tool is missing
  ready: { Way },
  version: string?,
  path: string?, -- the one the user gave
}
export type Browser = { id: string, name: string, version: string?, isFlatpak: boolean }
export type Work = {
  tool: string,
  way: Way,
  step: "download" | "check" | "unpack" | "remove",
  line: string,
  share: number?,
}
export type Cause =
  "download"
  | "digest"
  | "engine"
  | "capture"
  | "ports"
  | "certificate"
  | "browser"
  | "missing"
  | "send"
  | "computer"
  | "finish"
  | "host"
  | "service"
  | "container"
  | "talk"
  | "unknown"
export type Problem = { cause: Cause, line: string, tool: string? }
export type ProfileState = "open" | "asking" | "interrupted" | "closed"
export type Profile = {
  id: string,
  name: string,
  browser: string, -- of lib/browsers.luau, or "custom"
  proxy: string,
  language: string,
  isCaptured: boolean,
  state: ProfileState,
  usedAt: number,
}
export type Capture = { state: "off" | "starting" | "on", isRecording: boolean, startedAt: number?, count: number }
export type Phases = { dns: number, tcp: number, tls: number, wait: number, receive: number }
export type Answer = {
  status: number,
  version: string,
  size: number,
  total: number,
  phases: Phases,
  redirects: number,
  address: string,
  kind: string, -- the content type
  t: number,
}
export type Measure = { times: number, together: number, p50: number, p95: number, failed: number, limitedAt: number? }
-- What the request can do without, of lib/needs.luau. `removed` is nil when the site began to refuse.
export type Trim = { removed: { string }?, sent: number, t: number }
-- `isPlain` when it could not look like a browser, because curl-impersonate is missing.
export type Sending = {
  state: "idle" | "sending" | "measuring" | "trimming",
  answer: Answer?,
  measure: Measure?,
  trim: Trim?,
  tried: number?, -- how many went out to trim
  problem: string?,
  isPlain: boolean?,
}
export type Session = {
  isReady: boolean, -- the tools were looked for
  engine: string?, -- Podman or Docker
  tools: { [string]: Tool },
  browsers: { Browser },
  targets: { string }, -- what curl-impersonate can look like, the newest of each browser
  work: Work?,
  problem: Problem?,
  capture: Capture,
  profiles: { Profile },
  detail: { number: string, t: number }?,
  found: { t: number, isLooking: boolean }?,
  compared: { t: number, isGone: boolean }?,
  hits: { [string]: number }, -- how often each rule was applied, by its id
  sending: Sending,
  live: live.State?,
  address: string?, -- of this computer, seen from outside
  computer: computers.Computer?,
  host: hosts.Host?,
  proxies: { [string]: proxies.Result }, -- what the last try of each told, by its id
  triedAt: number?,
  containers: containers.Containers?,
  acting: string?, -- the id of the container that starts or stops
  log: { id: string, t: number }?,
}

local M = {}

function M.empty(): Session
  return {
    isReady = false,
    tools = {},
    browsers = {},
    targets = {},
    capture = { state = "off", isRecording = true, count = 0 },
    profiles = {},
    hits = {},
    proxies = {},
    sending = { state = "idle" },
  }
end

function M.has(session: Session, tool: string): boolean
  local found = session.tools[tool]

  return found ~= nil and found.way ~= nil
end

function M.profile(session: Session, id: string?): Profile?
  for _, profile in session.profiles do
    if profile.id == id then
      return profile
    end
  end

  return nil
end

-- Whether something of the plugin is running, which is what the bar shows.
function M.isInUse(session: Session): boolean
  if session.capture.state ~= "off" or (session.live and session.live.state ~= "off") then
    return true
  end

  for _, profile in session.profiles do
    if profile.state == "open" then
      return true
    end
  end

  return false
end

return table.freeze(M)
