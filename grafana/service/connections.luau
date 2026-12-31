--!strict
-- Connections: save, delete and test.

local apps = require("./app.luau")
local client = require("./client.luau")
local secrets = require("./secrets.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type App = apps.App
type Connection = types.Connection
type ReplyFn = types.ReplyFn

local TEST_TIMEOUT_MS = 10000
local TEST_PREFIX = "test-"
local FIELDS = table.freeze({ "name", "url", "auth", "username", "secretStore", "secretFile", "insecureTls", "orgId" })
local AUTH_KINDS: { [string]: boolean } = { basic = true, token = true, none = true }
local STORES: { [string]: boolean } = { keyring = true, file = true, external = true }

local M = {}

-- `base` with the form's fields on top, or nil when the address is not http(s).
local function merge(base: any, args: any, id: string): Connection?
  local merged: any = util.deepCopy(base or {})

  for _, field in FIELDS do
    if args[field] ~= nil then
      merged[field] = args[field]
    end
  end

  local url = string.gsub(util.trim(tostring(merged.url or "")), "/+$", "")

  if string.match(url, "^https?://[^/%s]+") == nil then
    return nil
  end

  return {
    id = id,
    name = util.asText(util.trim(tostring(merged.name or ""))) or (string.gsub(url, "^https?://", "")),
    url = url,
    auth = if AUTH_KINDS[merged.auth] then merged.auth else "basic",
    username = util.asText(merged.username),
    secretStore = if STORES[merged.secretStore] then merged.secretStore else secrets.defaultBackend(),
    secretFile = util.asText(merged.secretFile),
    insecureTls = merged.insecureTls == true,
    orgId = tonumber(merged.orgId),
  }
end

-- Forgets what depended on the old settings and fetches its cards again.
local function resetRuntime(app: App, id: string)
  app.authStopped[id], app.watches[id] = nil, nil
  app.datasources[id] = nil

  for _, card in app.config.cards do
    if card.connection == id then
      apps.schedule(app, card.id)
    end
  end
end

local function commit(app: App, connection: Connection, reply: ReplyFn)
  local list = app.config.connections
  local index = #list + 1

  for i, existing in list do
    if existing.id == connection.id then
      index = i
    end
  end

  list[index] = connection
  client.drop(app.client, connection.id)
  resetRuntime(app, connection.id)
  local saved = apps.save(app)
  reply({
    ok = saved,
    error = if saved then nil else "save_failed",
    id = connection.id,
    backend = connection.secretStore,
  })
end

function M.save(app: App, args: any, reply: ReplyFn)
  local existing = apps.findConnection(app, args.id)
  local id = if existing then existing.id else util.newId("g-", apps.takenIds(app))
  local connection = merge(existing, args, id)

  if connection == nil then
    reply({ ok = false, error = "bad_url" })
    return
  end

  local password = util.asText(args.password)
  secrets.forget(app.secrets, id)

  if password == nil or connection.auth == "none" or connection.secretStore == "external" then
    commit(app, connection, reply)
    return
  end

  secrets.set(app.secrets, connection, password, function(ok, err, backend)
    if ok then
      connection.secretStore = backend
      commit(app, connection, reply)
    else
      reply({ ok = false, error = "secret_store_failed", message = err })
    end
  end)
end

function M.delete(app: App, args: any, reply: ReplyFn)
  local connection = apps.findConnection(app, args.id)

  if connection == nil then
    reply({ ok = false, error = "not_found" })
    return
  end

  local used = apps.cardsUsing(app, connection.id)

  if used > 0 then
    reply({ ok = false, error = "in_use", count = used })
    return
  end

  table.remove(app.config.connections, table.find(app.config.connections, connection))
  secrets.delete(app.secrets, connection.id)
  client.drop(app.client, connection.id)
  resetRuntime(app, connection.id)
  apps.save(app)
  reply({ ok = true })
end

local function failed(step: string, response: client.Response, version: string?): types.Reply
  return {
    ok = false,
    step = step,
    error = response.error,
    status = response.status,
    message = response.message,
    version = version,
  }
end

local function testLogin(app: App, connection: Connection, secret: string?, version: string?, reply: ReplyFn)
  if connection.auth == "none" then
    reply({ ok = true, version = version })
    return
  end

  if secret == nil then
    reply({ ok = false, step = "user", error = "secret_missing", version = version })
    return
  end

  local options: client.Options = { path = "/api/user", timeoutMs = TEST_TIMEOUT_MS }

  client.request(app.client, connection, secret, options, function(response)
    if response.ok then
      local user = util.asTable(response.data)
      reply({ ok = true, version = version, login = util.asText(user.login) or util.asText(user.email) })
    else
      reply(failed("user", response, version))
    end
  end)
end

-- Two steps, so the message can tell a wrong address from a wrong password: /api/health needs no
-- login, /api/user does. Nothing is saved.
function M.test(app: App, args: any, reply: ReplyFn)
  local saved = apps.findConnection(app, args.id)
  local savedId = if saved then saved.id else "new"
  local connection = merge(saved, args, `{TEST_PREFIX}{savedId}`)

  if connection == nil then
    reply({ ok = false, step = "health", error = "bad_url" })
    return
  end

  local options: client.Options = { path = "/api/health", isAnonymous = true, timeoutMs = TEST_TIMEOUT_MS }

  client.request(app.client, connection, nil, options, function(health)
    if not health.ok then
      reply(failed("health", health))
      return
    end

    local version = util.asText(util.asTable(health.data).version)
    local typed = util.asText(args.password)
    local stored: Connection? = saved

    if typed or stored == nil then
      testLogin(app, connection, typed, version, reply)
      return
    end

    local lookup = table.clone(connection)
    lookup.id = stored.id

    secrets.get(app.secrets, lookup, function(secret)
      testLogin(app, connection, secret, version, reply)
    end)
  end)
end

return table.freeze(M)
