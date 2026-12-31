--!strict
-- What curl is told, and what it answers. The options go through a file, since any user can read arguments.

local browsers = require("./browsers.luau")
local needs = require("./needs.luau")
local proxies = require("./proxies.luau")
local requests = require("./requests.luau")
local sessions = require("./session.luau")

export type Files = { headers: string, body: string, sent: string }

local MOST_SECONDS = 50 -- under the minute that the host gives a command
local PROBE_SECONDS = 15
local TOGETHER = 20
local MOST_ADDRESS = 1000 -- bytes, for an answer that is only an address
local LIMITED = 429
local FIRST_ERROR = 400

local M = {}

local function option(name: string, value: string): string
  local escaped =
    string.gsub(string.gsub(value, '[\\"]', "\\%0"), "%c", { ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" })

  return `{name} = "{escaped}"`
end

-- What logs in has an option of its own, which takes it as it is.
local function addProxy(lines: { string }, address: string)
  local proxy = browsers.proxy(address)

  if proxy and proxy.user then
    table.insert(lines, option("proxy-user", `{proxy.user}:{proxy.password}`))
  end

  table.insert(lines, option("proxy", if proxy then browsers.proxyName(address) else address))
  table.insert(lines, option("noproxy", "")) -- or the environment could go around the one that was asked for
end

-- What every request of the measure shares with the single one. `cookies` is the value of a Cookie header.
local function common(request: requests.Request, files: Files, cookies: string): { string }
  local lines = {
    option("url", request.url),
    option("request", request.method),
    option("proto", "=http,https"),
    option("max-time", tostring(MOST_SECONDS)),
    "globoff",
    "silent",
    "compressed",
  }

  for _, header in requests.sentHeaders(request) do
    -- Without a value, curl would take the header out. A semicolon sends it empty.
    table.insert(
      lines,
      option("header", if header.value == "" then `{header.name};` else `{header.name}: {header.value}`)
    )
  end

  if cookies ~= "" then
    table.insert(lines, option("header", `cookie: {cookies}`))
  end

  if request.method == "HEAD" then
    table.insert(lines, "head")
  elseif request.body ~= "" then
    table.insert(lines, option("data-binary", `@{files.sent}`))
  end

  if request.proxy ~= "" then
    addProxy(lines, request.proxy)
  end

  if request.target ~= "" then
    table.insert(lines, option("impersonate", request.target))
  end

  return lines
end

function M.config(request: requests.Request, files: Files, cookies: string): string
  local lines = common(request, files, cookies)
  table.insert(lines, "location")
  table.insert(lines, option("dump-header", files.headers))
  table.insert(lines, option("output", files.body))
  table.insert(lines, option("write-out", "%{json}"))

  return table.concat(lines, "\n") .. "\n"
end

function M.measureConfig(request: requests.Request, files: Files, cookies: string): string
  local lines = common(request, files, cookies)
  table.insert(lines, option("output", "/dev/null"))
  table.insert(lines, option("write-out", "%{http_code} %{time_total}\n"))

  return table.concat(lines, "\n") .. "\n"
end

-- For lib/needs.luau: what the answer is like, without keeping it.
function M.probeConfig(request: requests.Request, files: Files, cookies: string): string
  local lines = common(request, files, cookies)
  table.insert(lines, option("max-time", tostring(PROBE_SECONDS)))
  table.insert(lines, option("output", "/dev/null"))
  table.insert(lines, option("write-out", "%{http_code} %{size_download} %{content_type}|%{errormsg}\n"))

  return table.concat(lines, "\n") .. "\n"
end

-- The same request through each of them, at once. The answers go to files that start with `exit`.
function M.proxiesConfig(list: { proxies.Proxy }, service: string, exit: string): string
  local lines = { "parallel", option("parallel-max", tostring(TOGETHER)) }

  for i, proxy in list do
    if i > 1 then
      table.insert(lines, "next")
    end

    addProxy(lines, proxy.address)
    table.insert(lines, option("url", service))
    table.insert(lines, option("proto", "=http,https"))
    table.insert(lines, option("max-time", tostring(PROBE_SECONDS)))
    table.insert(lines, option("max-filesize", tostring(MOST_ADDRESS)))
    table.insert(lines, "silent")
    table.insert(lines, option("output", exit .. proxy.id))
    local told = "%{http_code} %{http_connect} %{time_total} %{exitcode} %{errormsg}"
    table.insert(lines, option("write-out", `{proxy.id} {told}\n`))
  end

  return table.concat(lines, "\n") .. "\n"
end

function M.sample(line: string): needs.Sample
  local status, size, kind = string.match(line, "^(%d+) (%d+) ([^;|]*)")

  return { status = tonumber(status) or 0, size = tonumber(size) or 0, kind = kind or "" }
end

local function milliseconds(value: any): number
  return math.max(0, math.floor((tonumber(value) or 0) * 1000 + 0.5))
end

-- From the JSON that curl writes when it is done.
function M.answer(written: any, now: number): sessions.Answer
  local dns, tcp = milliseconds(written.time_namelookup), milliseconds(written.time_connect)
  local tls, first = milliseconds(written.time_appconnect), milliseconds(written.time_starttransfer)
  local total = milliseconds(written.time_total)
  local ready = math.max(tcp, tls)

  return {
    status = tonumber(written.http_code) or 0,
    version = tostring(written.http_version or ""),
    size = tonumber(written.size_download) or 0,
    total = total,
    phases = {
      dns = dns,
      tcp = math.max(0, tcp - dns),
      tls = if tls > 0 then math.max(0, tls - tcp) else 0,
      wait = math.max(0, first - ready),
      receive = math.max(0, total - first),
    },
    redirects = tonumber(written.num_redirects) or 0,
    address = tostring(written.remote_ip or ""),
    kind = tostring(written.content_type or ""),
    t = now,
  }
end

local function percentile(sorted: { number }, share: number): number
  return sorted[math.max(1, math.ceil(#sorted * share))] or 0
end

-- From one "status seconds" per line, in the order in which they ended. Status 0 is a request without an answer.
function M.measure(output: string, times: number, together: number): sessions.Measure
  local durations: { number } = {}
  local measure: sessions.Measure = { times = times, together = together, p50 = 0, p95 = 0, failed = 0 }
  local count = 0

  for status, seconds in string.gmatch(output, "(%d+) ([%d%.]+)") do
    local code = tonumber(status) or 0
    count += 1

    if code == 0 or code >= FIRST_ERROR then
      measure.failed += 1
    end

    if code == LIMITED and measure.limitedAt == nil then
      measure.limitedAt = count
    end

    if code > 0 then
      table.insert(durations, milliseconds(seconds))
    end
  end

  table.sort(durations)
  measure.p50, measure.p95 = percentile(durations, 0.5), percentile(durations, 0.95)
  measure.failed += math.max(0, times - count)

  return measure
end

return table.freeze(M)
