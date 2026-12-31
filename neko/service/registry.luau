--!strict
-- Whether a newer image waits, from the registry and from this computer.

local commands = require("./commands.luau")
local engine = require("./engine.luau")
local engines = require("../lib/engines.luau")
local flow = require("../shared/flow.luau")
local images = require("../lib/images.luau")
local room = require("../lib/room.luau")

local HOST = `https://{images.REGISTRY}`
local TYPES = {
  "application/vnd.oci.image.index.v1+json",
  "application/vnd.docker.distribution.manifest.list.v2+json",
}

local M = {}

local function get(url: string, headers: { string }): string?
  local response: HttpResponse = flow.await(function(onDone)
    if not noctalia.http({ url = url, headers = headers }, onDone) then
      onDone({ ok = false, status = 0, body = "" })
    end
  end)

  return if response.ok and response.status == 200 then response.body else nil
end

-- The digest of an image is the hash of its manifest, and the host does not give the header that has it.
local function newest(repository: string): string?
  local answer = get(`{HOST}/token?scope=repository:{repository}:pull`, {})
  local token = if answer then noctalia.json.decode(answer) else nil

  if type(token) ~= "table" or type(token.token) ~= "string" then
    return nil
  end

  local manifest = get(`{HOST}/v2/{repository}/manifests/{images.TAG}`, {
    `Authorization: Bearer {token.token}`,
    `Accept: {table.concat(TYPES, ", ")}`,
  })

  if manifest == nil then
    return nil
  end

  local result = commands.run({ "sh", "-c", [[printf %s "$1" | sha256sum]], "sh", manifest })

  return string.match(result.stdout, "^%x+")
end

function M.update(record: room.Record): room.Update?
  local image = images.find(record.image)
  local found = engine.image(record.engine, record.reference)

  if image == nil or found == nil then
    return nil
  elseif found.id ~= record.imageId then
    return "downloaded"
  end

  local digest = newest(images.repository(image, record.usesNvidia))

  return if digest and not engines.hasDigest(found.digests, digest) then "available" else nil
end

return table.freeze(M)
