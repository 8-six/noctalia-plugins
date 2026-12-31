--!strict
local gvariant = require("../lib/gvariant.luau")
local testing = require("../../.tools/testing.luau")
local tree = require("../lib/tree.luau")

local check = testing.check

local ADAPTER = "/org/bluez/hci0"
local AUDIO, CONTROL = `{ADAPTER}/dev_audio`, `{ADAPTER}/dev_control`
local SERVICE = `{CONTROL}/service0001`
local COMPANY = 0x521C
local ADDRESS = "F0:F1:F2:00:00:01"

local known = tree.load(
  gvariant.parse(
    `(\{objectpath '{ADAPTER}': \{'org.bluez.Adapter1': \{'Powered': <true>}}, '{AUDIO}': \{'org.bluez.Device1': `
      .. `\{'Address': <'{ADDRESS}'>, 'Name': <'QCY H3 Pro'>, 'Paired': <true>, 'Connected': <false>}}},)`
  )
)

local function changed(path: string, interface: string, changes: string, dropped: string?): (boolean, string?, string?)
  return tree.feed(
    known,
    `{path}: org.freedesktop.DBus.Properties.PropertiesChanged ('{interface}', \{{changes}}, {dropped or "@as []"})`
  )
end

local function added(path: string, interface: string, properties: string)
  tree.feed(
    known,
    `/: org.freedesktop.DBus.ObjectManager.InterfacesAdded (objectpath '{path}', \{'{interface}': \{{properties}}})`
  )
end

check("only what matters is kept", known[ADAPTER], nil)
check("paired", tree.paired(known), { AUDIO })
check("a change", changed(AUDIO, tree.DEVICE, "'Connected': <true>"), true)
check("is taken", tree.get(known, AUDIO, tree.DEVICE).Connected, true)
check("another line", tree.feed(known, "The name org.bluez is owned by :1.4"), false)

-- The bytes of the address are where the headphones put them, and the rest is zero.
local data = "0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xf1, 0xf0, 0xf2, 0x01, 0x00, 0x00"
added(
  CONTROL,
  tree.DEVICE,
  `'Name': <'QCY H3 Pro'>, 'ManufacturerData': <\{uint16 21020: <[byte {data}]>}>, 'RSSI': <int16 -50>`
)

check("the control side", tree.advertiser(known, ADDRESS, COMPANY, "QCY H3 Pro"), CONTROL)
check("of another pair", (tree.advertiser(known, "F0:F1:F2:00:00:09", COMPANY, "QCY H3 Pro")), nil)
check("has the same name", select(2, tree.advertiser(known, "F0:F1:F2:00:00:09", COMPANY, "QCY H3 Pro")), { CONTROL })
changed(CONTROL, tree.DEVICE, "", "['RSSI']")
check("a memory of an earlier scan", (tree.advertiser(known, ADDRESS, COMPANY, "QCY H3 Pro")), nil)

added(SERVICE, tree.SERVICE, `'Device': <objectpath '{CONTROL}'>, 'UUID': <'0000a002-0000-1000-8000-00805f9b34fb'>`)
added(
  `{SERVICE}/char1`,
  tree.CHARACTERISTIC,
  `'Service': <objectpath '{SERVICE}'>, 'UUID': <'00000002-0000-1000-8000-00805f9b34fb'>`
)
check("a service", tree.serviceOf(known, CONTROL, 0xA002), SERVICE)
check("of another device", tree.serviceOf(known, AUDIO, 0xA002), nil)
check("its characteristics", tree.characteristicsOf(known, SERVICE), { [2] = `{SERVICE}/char1` })

local isChanged, path, value = changed(`{SERVICE}/char1`, tree.CHARACTERISTIC, "'Value': <[byte 0x01, 0xff]>")
check("an announcement", { isChanged, path, value } :: { any }, { false, `{SERVICE}/char1`, "\1\255" } :: { any })

tree.feed(known, `/: org.freedesktop.DBus.ObjectManager.InterfacesRemoved (objectpath '{CONTROL}', ['{tree.DEVICE}'])`)
check("removed", known[CONTROL], nil)

testing.finish()
