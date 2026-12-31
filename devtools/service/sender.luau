--!strict
-- Sends a request of the HTTP client with curl, once or many times.

local commands = require("./commands.luau")
local curl = require("../lib/curl.luau")
local files = require("../lib/files.luau")
local needs = require("../lib/needs.luau")
local plan = require("../lib/plan.luau")
local requests = require("../lib/requests.luau")
local sessions = require("../lib/session.luau")
local storage = require("../shared/storage.luau")

-- What the panel leaves in files.SENDING, with the variables filled in.
export type Order = { request: requests.Request, times: number, together: number }

local CONFIG = `{files.PRIVATE}/curl.conf`
local SENT = `{files.PRIVATE}/request.body`
local OUTPUT = `{files.PRIVATE}/measure.txt`
local MOST_TIMES, MOST_TOGETHER = 200, 20
local TIMED_OUT, NO_ANSWER = 28, 0

local MEASURE = [[output=$1 times=$2 together=$3; shift 3
seq "$times" | xargs -P "$together" -I{} "$@" >"$output" 2>/dev/null]]

local job = commands.job()

local M = {}

function M.order(): Order?
  local value = storage.read(files.SENDING)

  if type(value) ~= "table" then
    return nil
  end

  return {
    request = requests.book({ draft = value.request }).draft,
    times = math.clamp(tonumber(value.times) or 1, 1, MOST_TIMES),
    together = math.clamp(tonumber(value.together) or 1, 1, MOST_TOGETHER),
  }
end

-- Those that the profile would send to this host, from what was captured of it.
function M.cookies(profile: string, url: string): string
  local host = string.match(url, "^%a+://[^/]-([^/@:]+)[:%d]*/") or string.match(url, "^%a+://([^/:]+)")
  local jar = if string.find(profile, "^[%w]+$") then storage.read(files.cookies(profile)) else nil
  local own = if type(jar) == "table" and host then jar[host] else nil
  local list: { string } = {}

  for name, value in if type(own) == "table" then own :: { [string]: any } else {} do
    table.insert(list, `{name}={value}`)
  end

  table.sort(list)

  return table.concat(list, "; ")
end

local function paths(): curl.Files
  return {
    headers = files.path(files.HEADERS) or "",
    body = files.path(files.BODY) or "",
    sent = files.path(SENT) or "",
  }
end

local function command(runner: plan.Runner, isImpersonated: boolean): { string }
  local program = if isImpersonated then "curl-impersonate" else "curl"
  local private = files.path(files.PRIVATE) or ""

  -- "-q" leaves the user's own .curlrc out.
  return plan.run(runner, program, { private }, { "-q", "--config", files.path(CONFIG) or "" })
end

function M.send(order: Order, runner: plan.Runner): sessions.Answer
  local request, own = order.request, paths()
  noctalia.writeFile(own.sent, request.body)
  noctalia.writeFile(own.body, "")
  noctalia.writeFile(own.headers, "")
  noctalia.writeFile(files.path(CONFIG) or "", curl.config(request, own, M.cookies(request.session, request.url)))

  local written: any = nil
  local code, line = commands.follow(job, command(runner, request.target ~= ""), function(said)
    written = written or noctalia.json.decode(said)
  end)

  if type(written) ~= "table" or tonumber(written.http_code) == NO_ANSWER then
    local reason = if type(written) == "table" then written.errormsg else nil
    commands.fail("send", if code == TIMED_OUT then "timeout" else tostring(reason or line))
  end

  return curl.answer(written, noctalia.nowMs())
end

function M.measure(order: Order, runner: plan.Runner): sessions.Measure
  local request, own = order.request, paths()
  local output = files.path(OUTPUT) or ""
  noctalia.writeFile(own.sent, request.body)
  noctalia.writeFile(
    files.path(CONFIG) or "",
    curl.measureConfig(request, own, M.cookies(request.session, request.url))
  )

  local words = { "sh", "-c", MEASURE, "sh", output, tostring(order.times), tostring(order.together) }
  local program = command(runner, request.target ~= "")
  commands.follow(job, table.move(program, 1, #program, #words + 1, words), function() end)

  return curl.measure(noctalia.readFile(output) or "", order.times, order.together)
end

-- Sends the request without one thing after the other. `onSent` gets how many went out.
function M.trim(order: Order, runner: plan.Runner, onSent: (number) -> ()): { needs.Unit }?
  local own = paths()
  local sent = 0
  noctalia.writeFile(own.sent, order.request.body)

  return needs.find(order.request, function(request)
    sent += 1
    onSent(sent)
    noctalia.writeFile(
      files.path(CONFIG) or "",
      curl.probeConfig(request, own, M.cookies(request.session, request.url))
    )
    local code, line = commands.follow(job, command(runner, request.target ~= ""), function() end)
    local sample = curl.sample(line)

    if sent == 1 and sample.status == NO_ANSWER then
      commands.fail("send", if code == TIMED_OUT then "timeout" else string.match(line, "|(.+)$") or line)
    end

    return sample
  end)
end

function M.abort()
  commands.cancel(job)
end

return table.freeze(M)
