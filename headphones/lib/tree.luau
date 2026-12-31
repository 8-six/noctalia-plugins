--!strict
-- The objects of BlueZ as `gdbus` tells them: adapters, devices, and what the devices offer.

local gvariant = require("./gvariant.luau")

export type Properties = { [string]: any }
export type Tree = { [string]: { [string]: Properties? }? } -- by path, then by interface

local DEVICE = "org.bluez.Device1"
local SERVICE = "org.bluez.GattService1"
local CHARACTERISTIC = "org.bluez.GattCharacteristic1"
local BATTERY = "org.bluez.Battery1"
local KEPT = { [DEVICE] = true, [SERVICE] = true, [CHARACTERISTIC] = true, [BATTERY] = true }

local STANDARD = "%-0000%-1000%-8000%-00805f9b34fb$" -- the end of a UUID that has only 16 bits of its own

-- An advertisement names the addresses of the audio side in this odd order. Earbuds have a second one, of the other bud.
local ORDERS = { { 13, 12, 14, 17, 16, 15 }, { 20, 19, 21, 24, 23, 22 } }

local M = {
  DEVICE = DEVICE,
  SERVICE = SERVICE,
  CHARACTERISTIC = CHARACTERISTIC,
  BATTERY = BATTERY,
}

local function add(tree: Tree, path: string, interfaces: { [string]: Properties })
  for name, known in interfaces do
    if KEPT[name] then
      local object = tree[path] or {}
      object[name] = known
      tree[path] = object
    end
  end
end

-- From the answer of GetManagedObjects.
function M.load(managed: any): Tree
  local tree: Tree = {}

  if type(managed) == "table" and type(managed[1]) == "table" then
    for path, interfaces in managed[1] do
      add(tree, path, interfaces)
    end
  end

  return tree
end

local function change(tree: Tree, path: string, values: { any }): string?
  local name, changes, dropped = values[1], values[2], values[3]
  local object = tree[path]
  local known = if object then object[name] else nil

  if known == nil then
    return nil
  end

  for property, value in changes do
    known[property] = value
  end

  for _, property in dropped do
    known[property] = nil
  end

  return if name == CHARACTERISTIC then changes.Value else nil
end

-- Takes a line of `gdbus monitor`. Says whether it changed the tree, and the path and the value that a characteristic
-- announced.
function M.feed(tree: Tree, line: string): (boolean, string?, string?)
  local path, signal, rest = string.match(line, "^(/%S*): [%w%.]+%.(%w+) (.+)$")

  if path == nil or rest == nil then
    return false, nil, nil
  end

  local values = gvariant.parse(rest)

  if type(values) ~= "table" then
    return false, nil, nil
  end

  if signal == "InterfacesAdded" then
    add(tree, values[1], values[2])
  elseif signal == "InterfacesRemoved" then
    local object = tree[values[1]]

    for _, name in values[2] do
      if object then
        object[name] = nil
      end
    end

    if object and next(object) == nil then
      tree[values[1]] = nil
    end
  elseif signal == "PropertiesChanged" then
    local announced = change(tree, path, values)

    return announced == nil, if announced then path else nil, announced
  end

  return true, nil, nil
end

function M.get(tree: Tree, path: string, interface: string): Properties
  local object = tree[path]

  return if object then object[interface] or {} else {}
end

-- The paths that have an interface, in a stable order.
local function having(tree: Tree, interface: string): { string }
  local paths = {}

  for path, object in tree do
    if object and object[interface] then
      table.insert(paths, path)
    end
  end

  table.sort(paths)

  return paths
end

function M.paired(tree: Tree): { string }
  local paths = {}

  for _, path in having(tree, DEVICE) do
    if M.get(tree, path, DEVICE).Paired == true then
      table.insert(paths, path)
    end
  end

  return paths
end

local function shortUuid(known: Properties): number?
  local uuid = known.UUID

  if type(uuid) ~= "string" or not string.find(uuid, STANDARD) then
    return nil
  end

  return tonumber(string.sub(uuid, 1, 8), 16)
end

function M.serviceOf(tree: Tree, device: string, service: number): string?
  for _, path in having(tree, SERVICE) do
    local known = M.get(tree, path, SERVICE)

    if known.Device == device and shortUuid(known) == service then
      return path
    end
  end

  return nil
end

-- By their short UUID.
function M.characteristicsOf(tree: Tree, service: string): { [number]: string? }
  local found: { [number]: string? } = {}

  for _, path in having(tree, CHARACTERISTIC) do
    local known = M.get(tree, path, CHARACTERISTIC)
    local uuid = shortUuid(known)

    if known.Service == service and uuid then
      found[uuid] = path
    end
  end

  return found
end

local function names(data: string, address: string): boolean
  for _, order in ORDERS do
    if #data >= math.max(table.unpack(order)) then
      local parts = {}

      for i, position in order do
        parts[i] = string.format("%02X", string.byte(data, position))
      end

      if table.concat(parts, ":") == address then
        return true
      end
    end
  end

  return false
end

-- The control side of headphones, which has an address of its own: the device that advertises the address of the audio
-- side, and a list of the ones nearby that only have the same name.
function M.advertiser(tree: Tree, address: string, company: number, name: string): (string?, { string })
  local near = {}

  for _, path in having(tree, DEVICE) do
    local device = M.get(tree, path, DEVICE)
    local advertised: any = device.ManufacturerData
    local data = if type(advertised) == "table" then advertised[company] else nil

    -- Without a signal strength it is a memory of an earlier scan.
    if type(data) == "string" and (device.RSSI ~= nil or device.Connected == true) then
      if names(data, address) then
        return path, near
      elseif string.find(tostring(device.Name), name, 1, true) == 1 then
        table.insert(near, path)
      end
    end
  end

  return nil, near
end

return table.freeze(M)
