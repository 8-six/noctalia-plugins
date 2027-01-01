--!strict
-- HTTP to Grafana, only to read: a request without a body is a GET, and the only body that leaves is a query.
-- Authentication, a queue per connection, deadlines, a size limit and error kinds.
-- An answer that arrives after its deadline is dropped.

local json = require("../lib/json.luau")
local turns = require("../shared/turns.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Connection = types.Connection

export type Options = {
  path: string,
  body: any?, -- a table is sent as JSON, and only to QUERY_PATH
  timeoutMs: number?,
  isAnonymous: boolean?,
}

-- error: refused (it could write), transport, timeout, offline, cancelled, auth, forbidden, notfound, server, client,
-- too_big, bad_json, secret_missing or internal.
export type Response = { ok: boolean, status: number, data: any?, error: string?, message: string?, bytes: number? }

export type OnResponse = (Response) -> ()

export type Client = {
  queues: { [string]: { Job }? },
  running: { [string]: number? },
  active: { [number]: Job? },
  nextId: number,
  turns: turns.Turns,
}

type Job = {
  id: number,
  connection: Connection,
  secret: string?,
  options: Options,
  body: string?,
  deadline: number,
  onResponse: OnResponse,
}

local QUERY_PATH = "/api/ds/query"
local MAX_PARALLEL = 4
local MAX_BYTES = 16 * 1024 * 1024 -- four of them, and what they decode to, have 128 MB
local DEFAULT_TIMEOUT_MS = 15000
local MESSAGE_BYTES = 160
local STATUS_ERRORS: { [number]: string? } = { [401] = "auth", [403] = "forbidden", [404] = "notfound" }

local M = {}

local pump: (client: Client, key: string) -> ()

function M.new(queue: turns.Turns): Client
  return { queues = {}, running = {}, active = {}, nextId = 0, turns = queue }
end

local function failure(kind: string, status: number?, message: string?): Response
  return { ok = false, status = status or 0, error = kind, message = message }
end

-- A failed query answers {"results": {"A": {"error": …}}}; other failures have a message.
local function errorMessage(data: any, body: string): string?
  local fields = util.asTable(data)
  local message = util.asText(fields.message) or util.asText(fields.error)

  for _, result in util.asTable(fields.results) do
    message = message or util.asText(util.asTable(result).error)
  end

  return message or util.asText(string.sub(body, 1, MESSAGE_BYTES))
end

local function readResponse(raw: HttpResponse): Response
  if not raw.ok then
    return failure("transport")
  end

  local body, status = raw.body or "", raw.status

  if #body > MAX_BYTES then
    return failure("too_big", status)
  end

  local data = if body ~= "" then json.decode(body) else nil

  if status < 200 or status >= 300 then
    local kind = STATUS_ERRORS[status] or (if status >= 500 then "server" else "client")
    return failure(kind, status, errorMessage(data, body))
  end

  -- A login proxy answers 200 with an HTML page.
  if body ~= "" and data == nil then
    return failure("bad_json", status)
  end

  return { ok = true, status = status, data = data, bytes = #body }
end

local function buildRequest(job: Job): HttpRequest
  local connection, options = job.connection, job.options
  local headers = { "Accept: application/json" }

  if job.body then
    table.insert(headers, "Content-Type: application/json")
  end

  if connection.orgId then
    table.insert(headers, `X-Grafana-Org-Id: {connection.orgId}`)
  end

  local request: HttpRequest = {
    url = `{connection.url}{options.path}`,
    method = if job.body then "POST" else "GET",
    headers = headers,
    body = job.body,
    follow_redirects = true,
    allow_insecure_tls = connection.insecureTls == true,
  }

  if options.isAnonymous or connection.auth == "none" then
    return request
  end

  if connection.auth == "token" then
    table.insert(headers, `Authorization: Bearer {job.secret or ""}`)
  else
    request.basic_username = connection.username or ""
    request.basic_password = job.secret or ""
  end

  return request
end

local function finish(client: Client, job: Job, response: Response)
  if client.active[job.id] == nil then
    return
  end

  local key = job.connection.id
  client.active[job.id] = nil
  client.running[key] = math.max(0, (client.running[key] or 1) - 1)
  -- First, because an error in the answer would leave the queue waiting.
  pump(client, key)
  job.onResponse(response)
end

local function start(client: Client, job: Job)
  local key = job.connection.id
  client.running[key] = (client.running[key] or 0) + 1
  client.active[job.id] = job
  job.deadline = noctalia.nowMs() + (job.options.timeoutMs or DEFAULT_TIMEOUT_MS)

  -- Reading a large answer and using it are two turns. Whoever waits hears of an error in either of them.
  local isStarted = noctalia.http(buildRequest(job), function(raw)
    local response: Response

    local function onError(message: string)
      local isFull = string.find(message, "not enough memory", 1, true) ~= nil
      local failed = failure(if isFull then "too_big" else "internal", nil, message)

      if client.active[job.id] then
        finish(client, job, failed)
      else
        job.onResponse(failed)
      end
    end

    turns.add(client.turns, function()
      response = readResponse(raw)

      turns.add(client.turns, function()
        finish(client, job, response)
      end, onError)
    end, onError)
  end)

  if not isStarted then
    finish(client, job, failure("transport"))
  end
end

-- Starts queued requests while the connection has room.
function pump(client: Client, key: string)
  local queue = client.queues[key]

  while queue and #queue > 0 and (client.running[key] or 0) < MAX_PARALLEL do
    local job = table.remove(queue, 1)

    if job then
      start(client, job)
    end
  end
end

function M.request(client: Client, connection: Connection, secret: string?, options: Options, onResponse: OnResponse)
  if noctalia.getSetting("shell.offline_mode") == true then
    onResponse(failure("offline"))
    return
  end

  local body = options.body

  if body ~= nil and options.path ~= QUERY_PATH then
    onResponse(failure("refused"))
    return
  end

  if type(body) == "table" then
    body = noctalia.json.encode(body)
  end

  client.nextId += 1
  local queue = client.queues[connection.id] or {}
  client.queues[connection.id] = queue
  table.insert(queue, {
    id = client.nextId,
    connection = connection,
    secret = secret,
    options = options,
    body = body,
    deadline = math.huge,
    onResponse = onResponse,
  })
  pump(client, connection.id)
end

-- Ends the requests that passed their deadline.
function M.tick(client: Client, nowMs: number)
  local expired: { Job } = {}

  for _, job in client.active do
    if nowMs > job.deadline then
      table.insert(expired, job)
    end
  end

  for _, job in expired do
    finish(client, job, failure("timeout"))
  end
end

function M.busy(client: Client): number
  local count = 0

  for _ in client.active do
    count += 1
  end

  return count
end

-- Cancels what a deleted or edited connection still had in the queue.
function M.drop(client: Client, connectionId: string)
  local queue = client.queues[connectionId] or {}
  client.queues[connectionId] = nil

  for _, job in queue do
    job.onResponse(failure("cancelled"))
  end
end

-- A failed response as the answer to a command.
function M.failureReply(response: Response?): types.Reply
  if response == nil then
    return { ok = false, error = "unknown" }
  end

  return { ok = false, error = response.error, status = response.status, message = response.message }
end

return table.freeze(M)
