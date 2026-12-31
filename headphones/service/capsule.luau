--!strict
-- A session with the SOUNDPEATS Capsule3 Pro+. A setting has no answer: the earbuds announce it when it changed.

local capsule = require("../lib/capsule.luau")
local flow = require("../shared/flow.luau")
local gatt = require("./gatt.luau")
local headset = require("../lib/headset.luau")
local link = require("./link.luau")
local log = require("../lib/log.luau")
local record = require("../lib/record.luau")
local session = require("./session.luau")

type Capsule = {
  context: link.Context,
  gatt: gatt.Gatt,
  state: headset.State,
  noise: number, -- the record that this firmware has for it
  isTold: boolean,
}

local TARGET = { service = 0xA001, company = 0x522C, name = capsule.NAME }
local VERSION, BATTERY, CURVE, GESTURES, COMMAND, SETTINGS = 0x07, 0x08, 0x0B, 0x0D, 0x1001, 0x1002
local SETTLE_MS, READS = 600, 3

local M = { NAME = capsule.NAME, FEATURES = capsule.FEATURES }

local function takeSettings(self: Capsule, value: string)
  self.noise = capsule.take(self.state, value) or self.noise
  self.context.onState()
end

local function takeBattery(self: Capsule, value: string)
  capsule.takeBattery(self.state, value)
  self.context.onState()
end

local function takeGestures(self: Capsule, value: string)
  capsule.takeGestures(self.state, value)
  self.context.onState()
end

local function takeCurve(self: Capsule, value: string)
  self.state.equalizer = capsule.curveOf(value)
  self.context.onState()
end

-- A characteristic that cannot be read leaves its settings out.
local function read(self: Capsule, characteristic: number, take: (Capsule, string) -> ())
  if not gatt.has(self.gatt, characteristic) then
    return
  end

  local isDone, result = pcall(gatt.read, self.gatt, characteristic)

  if isDone then
    take(self, result)
  elseif link.reasonOf(result) == "refused" then
    log.warn(string.format("the characteristic %04x cannot be read", characteristic))
  else
    error(result, 0)
  end
end

local function send(self: Capsule, setting: record.Record)
  self.isTold = false
  gatt.write(self.gatt, COMMAND, record.packet(setting.id, setting.value))
end

local function isOpen(self: Capsule): boolean
  return gatt.isOpen(self.gatt)
end

local function waitTold(self: Capsule)
  link.till(
    self.context,
    function()
      return self.isTold
    end,
    SETTLE_MS,
    function()
      return isOpen(self)
    end
  )
end

local function pause(self: Capsule)
  link.pause(self.context, SETTLE_MS, function()
    return isOpen(self)
  end)
end

-- For what the settings leave out. It comes as an announcement.
local function request(self: Capsule, id: number)
  send(self, { id = record.REQUEST, value = string.char(id) })
  waitTold(self)
end

-- Another device may have changed the touches and the curve, which the earbuds do not announce.
local function readUnannounced(self: Capsule)
  read(self, GESTURES, takeGestures)

  if self.state.firmware and capsule.hasEqualizer(self.state.firmware) then
    read(self, CURVE, takeCurve)
  end
end

local function refresh(self: Capsule)
  read(self, BATTERY, takeBattery)
  read(self, SETTINGS, takeSettings)
end

local function load(self: Capsule)
  local firmware = capsule.firmwareOf(gatt.read(self.gatt, VERSION)) or link.fail("wrong_model")
  self.state.firmware = firmware

  gatt.notify(self.gatt, SETTINGS, function(value)
    self.isTold = true
    takeSettings(self, value)
    flow.fire(self.context.event)
  end)
  gatt.notify(self.gatt, BATTERY, function(value)
    takeBattery(self, value)
  end)

  refresh(self)
  request(self, record.LDAC)
  request(self, record.TWO_DEVICES)

  if self.state.noise == nil then
    request(self, record.NOISE_SIMPLE)
    request(self, record.NOISE)
  end

  readUnannounced(self)
end

-- Sends a setting and waits until the earbuds have it.
local function change(self: Capsule, key: string, value: any)
  send(self, capsule.encode(key, value, self.noise) or link.fail("refused"))

  for _ = 1, READS do
    waitTold(self)

    if headset.has(self.state, key, value) then
      return
    end

    read(self, SETTINGS, takeSettings)

    if headset.has(self.state, key, value) then
      return
    end
  end

  link.fail("refused")
end

-- The earbuds have LDAC or a second device. Like SOUNDPEATS' app, this first sends the opposite of the other one.
local function changeExclusive(self: Capsule, key: string, isOn: boolean)
  local isLdac = key == "ldac"
  local chosen = if isLdac then record.LDAC else record.TWO_DEVICES
  local other = if isLdac then record.TWO_DEVICES else record.LDAC

  -- Without LDAC they do not have to go on to a second device.
  if isOn or not isLdac then
    send(self, { id = other, value = if isOn then "\0" else "\1" })
    pause(self)
  end

  send(self, { id = chosen, value = if isOn then "\1" else "\0" })
  pause(self)
  request(self, record.LDAC)
  request(self, record.TWO_DEVICES)
end

local function changeGesture(self: Capsule, value: any)
  gatt.write(self.gatt, GESTURES, capsule.encodeGesture(value) or link.fail("refused"))
  pause(self)
  read(self, GESTURES, takeGestures)

  if not headset.has(self.state, "key", value) then
    link.fail("refused")
  end
end

local function changeCurve(self: Capsule, value: headset.Curve)
  if self.state.equalizer == nil then
    link.fail("refused") -- it may be tuned for another model
  end

  local encoded = capsule.encodeCurve(value) or link.fail("refused")
  gatt.write(self.gatt, CURVE, encoded)
  takeCurve(self, encoded) -- SOUNDPEATS' app does not read it back either
end

function M.open(context: link.Context, audio: string, _: string): session.Session
  local self: Capsule = {
    context = context,
    gatt = gatt.open(context, audio, TARGET),
    state = { battery = {}, keys = {} },
    noise = record.NOISE_SIMPLE,
    isTold = false,
  }
  local isDone, problem = pcall(load, self)

  if not isDone then
    gatt.close(self.gatt)
    error(problem, 0)
  end

  return {
    state = self.state,
    isOpen = function()
      return isOpen(self)
    end,
    close = function()
      gatt.close(self.gatt)
    end,
    restarts = function()
      return capsule.RESTARTS
    end,
    isDue = function()
      return false
    end,
    attend = function() end,
    refresh = function()
      refresh(self)
      readUnannounced(self)
    end,
    apply = function(key, value)
      if key == "equalizer" then
        changeCurve(self, value)
      elseif key == "key" then
        changeGesture(self, value)
      elseif table.find(capsule.RESTARTS, key) then
        changeExclusive(self, key, value == true)
      else
        change(self, key, value)
      end
    end,
  }
end

return table.freeze(M)
