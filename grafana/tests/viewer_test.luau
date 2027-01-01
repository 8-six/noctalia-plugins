--!strict
-- The cards of a widget, and when it tells the service about them.

local testing = require("../../.tools/testing.luau")

local keys = require("../lib/keys.luau")
local viewer = require("../lib/viewer.luau")

local check = testing.check

local beats: { string } = {}
local watchers: { [string]: (any) -> () } = {}
local host: any = noctalia

host.setUpdateInterval = function() end
host.state = {
  get = function()
    return nil
  end,
  set = function(key: string, value: any)
    if key == keys.HEARTBEAT then
      table.insert(beats, table.concat(value.cards, ","))
    end
  end,
  watch = function(key: string, callback: (any) -> ())
    watchers[key] = callback
  end,
}

local function card(id: string): any
  return { id = id, source = { upstream = { spec = { title = `Title {id}` } } }, overrides = {} }
end

local function config(startedAt: number, bar: { string }?): any
  return {
    cards = { card("a"), card("b"), card("c") },
    layout = { columns = 2, order = { "a", "b", "c" }, bar = bar },
    connections = {},
    startedAt = startedAt,
  }
end

local function ids(view: viewer.Viewer): { string }
  local list: { string } = {}

  for i, found in view.cards do
    list[i] = if found then found.id else "-"
  end

  return list
end

local view = viewer.new("bar", { "", "c" }, function() end)
local receive = watchers[keys.CONFIG]
table.clear(beats)

receive(config(1))
check("without a choice, the first card", ids(view), { "a", "c" })
check("the service hears of them", beats, { "a,c" })

receive(config(1))
check("and not again when nothing changed", #beats, 1)

receive(config(1, { "b", "a" }))
check("all the cards chosen for the bar", ids(view), { "b", "a", "c" })
check("and the setting each comes from", view.settingOf, { 1, 1, 2 })

receive(config(2, { "b", "a" }))
check("a service that started again knows nothing", beats, { "a,c", "b,a,c", "b,a,c" })

receive(config(2, { "b" }))
check("one less", ids(view), { "b", "c" })

testing.finish()
