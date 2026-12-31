--!strict
-- Characteristics of the control side of headphones. BlueZ ends a scan and a subscription together with the program that
-- asked for them, so `bluetoothctl` stays and holds them. Everything else are single calls.

local bus = require("./bus.luau")
local flow = require("../shared/flow.luau")
local gvariant = require("../lib/gvariant.luau")
local link = require("./link.luau")
local program = require("../shared/program.luau")
local tree = require("../lib/tree.luau")

-- Which service to reach, and how the headphones advertise it.
export type Target = { service: number, company: number, name: string }

export type Gatt = {
  context: link.Context,
  device: string,
  isEnded: boolean,
  characteristics: { [number]: string? },
  holder: program.Program,
  answers: { [string]: number }, -- how often the holder said what matters
  listened: { string },
}

local SCAN_MS, RESOLVE_MS, HOLDER_MS, NOTIFY_MS = 20000, 30000, 3000, 5000
local CONNECT_TRIES, CONNECT_S, CONNECT_PAUSE_MS = 3, 25, 1000
local SMALLEST_MTU, OVERHEAD = 23, 3
local READY, REFUSED = "Agent registered", "Failed to start notify"
local START_SCAN, STOP_SCAN = "menu scan\ntransport le\nback\nscan on\n", "scan off\n"

local connected: { [string]: boolean? } = {} -- the devices that were connected here

local M = {}

function M.isOpen(self: Gatt): boolean
  return self.holder.isOpen and bus.get(self.device, tree.DEVICE, "Connected") == true
end

local function openHolder(context: link.Context): (program.Program, { [string]: number })
  local answers = { [READY] = 0, [REFUSED] = 0 }

  local holder = program.start(context.event, { "bluetoothctl" }, `{READY}|{REFUSED}`, function(line)
    for words, count in answers do
      if string.find(line, words, 1, true) then
        answers[words] = count + 1
        flow.fire(context.event)
      end
    end
  end)

  return holder or link.fail("closed"), answers
end

-- The device that has the service: the audio side itself, or the control side that a scan finds.
local function find(context: link.Context, holder: program.Program, audio: string, target: Target): string
  if tree.serviceOf(bus.tree(), audio, target.service) then
    return audio
  end

  local address = bus.get(audio, tree.DEVICE, "Address")
  local found: string? = nil

  local function look(): boolean
    found = (tree.advertiser(bus.tree(), address, target.company, target.name))

    return found ~= nil
  end

  if not look() then
    program.write(holder, START_SCAN)
    link.till(context, look, SCAN_MS)
    program.write(holder, STOP_SCAN)
  end

  -- Some firmware may name no address. A single pair of this model nearby is ours.
  local _, near = tree.advertiser(bus.tree(), address, target.company, target.name)

  return found or (if #near == 1 then near[1] else nil) or link.fail("not_found")
end

local function connect(context: link.Context, device: string)
  local problem: string? = nil

  for try = 1, CONNECT_TRIES do
    problem = select(2, bus.call(device, `{tree.DEVICE}.Connect`, nil, CONNECT_S))

    if problem == nil then
      break
    end

    link.pause(context, try * CONNECT_PAUSE_MS)
  end

  if problem then
    link.fail("not_found")
  end

  local isResolved = link.till(context, function()
    return bus.get(device, tree.DEVICE, "ServicesResolved") == true
  end, RESOLVE_MS)

  if not isResolved then
    link.fail("silent")
  end
end

-- Connects to the headphones whose audio side is a device of BlueZ.
function M.open(context: link.Context, audio: string, target: Target): Gatt
  local holder, answers = openHolder(context)
  local self: Gatt = {
    context = context,
    device = audio,
    isEnded = false,
    characteristics = {},
    holder = holder,
    answers = answers,
    listened = {},
  }

  local isDone, problem = pcall(function()
    link.till(context, function()
      return answers[READY] > 0
    end, HOLDER_MS)

    self.device = find(context, holder, audio, target)

    if bus.get(self.device, tree.DEVICE, "Connected") ~= true then
      connected[self.device] = true
    end

    connect(context, self.device)

    local service = tree.serviceOf(bus.tree(), self.device, target.service) or link.fail("not_found")
    self.characteristics = tree.characteristicsOf(bus.tree(), service)
  end)

  if not isDone then
    M.close(self)
    error(problem, 0)
  end

  return self
end

function M.close(self: Gatt)
  if self.isEnded then
    return
  end

  self.isEnded = true

  for _, path in self.listened do
    bus.listen(path, nil)
  end

  program.stop(self.holder)

  if connected[self.device] then
    connected[self.device] = nil
    bus.call(self.device, `{tree.DEVICE}.Disconnect`)
  end
end

-- When the plugin ends. Nobody is left to wait for the answers.
function M.abandon()
  for device in connected do
    bus.send(device, `{tree.DEVICE}.Disconnect`)
  end
end

local function pathOf(self: Gatt, characteristic: number): string
  return self.characteristics[characteristic] or link.fail("not_found")
end

-- A call that failed because the headphones left says so.
local function check(self: Gatt, problem: string?)
  if problem then
    link.fail(if M.isOpen(self) then "refused" else "closed")
  end
end

function M.has(self: Gatt, characteristic: number): boolean
  return self.characteristics[characteristic] ~= nil
end

function M.read(self: Gatt, characteristic: number): string
  local path = pathOf(self, characteristic)
  local answer, problem = bus.call(path, `{tree.CHARACTERISTIC}.ReadValue`, { "{}" })
  check(self, problem)

  return if type(answer) == "table" and type(answer[1]) == "string" then answer[1] else ""
end

-- How many bytes fit in one write.
function M.sizeOf(self: Gatt, characteristic: number): number
  local size = bus.get(pathOf(self, characteristic), tree.CHARACTERISTIC, "MTU")

  return math.max(SMALLEST_MTU, tonumber(size) or 0) - OVERHEAD
end

function M.write(self: Gatt, characteristic: number, data: string)
  local path = pathOf(self, characteristic)
  local flags = bus.get(path, tree.CHARACTERISTIC, "Flags") or {}
  local kind = if table.find(flags, "write-without-response") then "command" else "request"
  local arguments = { gvariant.bytes(data), `\{'type': <'{kind}'>}` }
  check(self, select(2, bus.call(path, `{tree.CHARACTERISTIC}.WriteValue`, arguments)))
end

-- Hands over every value that the headphones announce from now on.
function M.notify(self: Gatt, characteristic: number, listener: (value: string) -> ())
  local path = pathOf(self, characteristic)
  local refusals = self.answers[REFUSED]
  bus.listen(path, listener)
  table.insert(self.listened, path)
  program.write(self.holder, `menu gatt\nselect-attribute {path}\nnotify on\nback\n`)

  -- BlueZ tells that it worked, since bluetoothctl does not always.
  local isAnswered = link.till(
    self.context,
    function()
      return bus.get(path, tree.CHARACTERISTIC, "Notifying") == true or self.answers[REFUSED] > refusals
    end,
    NOTIFY_MS,
    function()
      return M.isOpen(self)
    end
  )

  if not isAnswered or self.answers[REFUSED] > refusals then
    link.fail("silent")
  end
end

return table.freeze(M)
