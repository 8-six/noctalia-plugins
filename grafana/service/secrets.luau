--!strict
-- Passwords and tokens. Only the service uses this module, and they stay in its memory: never in
-- noctalia.state, the log or JSON.

local log = require("../lib/log.luau")
local types = require("../lib/types.luau")

type Connection = types.Connection

export type Vault = { cache: { [string]: string? } }
type OnSecret = (secret: string?, err: string?) -> ()
type OnStored = (ok: boolean, err: string?, backend: types.SecretStore) -> ()

-- The attribute the old plugin id used: changing it would orphan saved passwords.
local KEYRING_APP = "noctalia-grafana"
local LOOKUP_TIMEOUT_MS = 10000
local STORE_TIMEOUT_MS = 15000
local STORE_SCRIPT =
  'secret-tool store --label="$2" application "$3" connection "$4" < "$1"; rc=$?; rm -f "$1"; exit $rc'

local M = {}

function M.new(): Vault
  return { cache = {} }
end

function M.defaultBackend(): types.SecretStore
  return if noctalia.commandExists("secret-tool") then "keyring" else "file"
end

-- Connection ids come from config.json, which a person can edit: keep them inside the folder.
local function secretPath(id: string): string?
  local dir = noctalia.pluginDataDir()
  return if dir and string.match(id, "^[%w%-]+$") then `{dir}/secrets/{id}` else nil
end

local function readSecret(path: string?): string?
  local text = if path then noctalia.readFile(path) else nil
  local secret = string.gsub(text or "", "[\r\n]+$", "")

  return if secret ~= "" then secret else nil
end

local function lookUpKeyring(id: string, onSecret: OnSecret)
  local command = { "secret-tool", "lookup", "application", KEYRING_APP, "connection", id }

  local isStarted = noctalia.runAsync(command, function(result)
    if result.exitCode == 0 and result.stdout ~= "" then
      onSecret((string.gsub(result.stdout, "[\r\n]+$", "")), nil)
    else
      onSecret(nil, if result.timedOut then "keyring_timeout" else "secret_missing")
    end
  end, LOOKUP_TIMEOUT_MS)

  if not isStarted then
    onSecret(nil, "keyring_unavailable")
  end
end

-- Where the secret is depends on `connection.secretStore`:
--   keyring   secret-tool (libsecret); the value goes through its stdin, never the command line
--   file      <plugin data>/secrets/<id>, mode 0600
--   external  a file you manage (pass, sops), read only
function M.get(vault: Vault, connection: Connection, onSecret: OnSecret)
  local id = connection.id

  if connection.auth == "none" or vault.cache[id] then
    onSecret(vault.cache[id], nil)
    return
  end

  local function deliver(secret: string?, err: string?)
    if secret then
      vault.cache[id] = secret
    end

    onSecret(secret, if secret then nil else err or "secret_missing")
  end

  if connection.secretStore == "keyring" then
    lookUpKeyring(id, deliver)
  elseif connection.secretStore == "external" then
    local path = connection.secretFile or ""
    deliver(if path ~= "" then readSecret(noctalia.expandPath(path)) else nil)
  else
    deliver(readSecret(secretPath(id)))
  end
end

local function storeInFile(vault: Vault, connection: Connection, secret: string, onStored: OnStored)
  local path = secretPath(connection.id)

  if path == nil then
    onStored(false, "no_data_dir", "file")
    return
  end

  local hasDir, dirErr = noctalia.mkdirAll((string.gsub(path, "/[^/]+$", "")))

  if not hasDir then
    onStored(false, dirErr, "file")
    return
  end

  local ok, err = noctalia.writeFile(path, secret)

  if ok then
    vault.cache[connection.id] = secret
  end

  onStored(ok, err, "file")
end

local function removeFile(path: string?)
  if path == nil or not noctalia.fileExists(path) then
    return
  end

  local ok, err = noctalia.removeFile(path)

  if not ok then
    log.warn(`could not remove a secret file: {err}`)
  end
end

-- secret-tool reads the value from a 0600 temporary file that the script removes.
local function storeInKeyring(vault: Vault, connection: Connection, secret: string, onStored: OnStored)
  local id = connection.id
  local path = secretPath(id)
  local dir = noctalia.pluginDataDir()
  local temporary = `{dir}/.secret-{id}`

  if dir == nil or path == nil or not noctalia.writeFile(temporary, secret) then
    onStored(false, "tmp_write_failed", "keyring")
    return
  end

  local command = { "sh", "-c", STORE_SCRIPT, "sh", temporary, `Grafana: {connection.name}`, KEYRING_APP, id }

  local isStarted = noctalia.runAsync(command, function(result)
    removeFile(temporary)

    if result.exitCode ~= 0 then
      log.warn(`keyring refused the password ({result.exitCode}); using a 0600 file`)
      storeInFile(vault, connection, secret, onStored)

      return
    end

    vault.cache[id] = secret
    removeFile(path)
    onStored(true, nil, "keyring")
  end, STORE_TIMEOUT_MS)

  if not isStarted then
    removeFile(temporary)
    storeInFile(vault, connection, secret, onStored)
  end
end

function M.set(vault: Vault, connection: Connection, secret: string, onStored: OnStored)
  local backend = connection.secretStore or M.defaultBackend()

  if backend == "external" then
    onStored(false, "external_readonly", backend)
  elseif backend == "keyring" then
    storeInKeyring(vault, connection, secret, onStored)
  else
    storeInFile(vault, connection, secret, onStored)
  end
end

function M.forget(vault: Vault, id: string)
  vault.cache[id] = nil
end

function M.delete(vault: Vault, id: string)
  M.forget(vault, id)
  removeFile(secretPath(id))

  if noctalia.commandExists("secret-tool") then
    noctalia.runAsync({ "secret-tool", "clear", "application", KEYRING_APP, "connection", id })
  end
end

return table.freeze(M)
