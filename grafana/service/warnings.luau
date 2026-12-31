--!strict
-- Tells when a value passes the limit that its card chose, and when it is back.

local apps = require("./app.luau")
local cardlib = require("../lib/card.luau")
local limits = require("../lib/limits.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")

local M = {}

function M.check(app: apps.App, card: types.Card, model: types.Model)
  local limit = card.warn
  local reading = if limit then limits.worst(model) else nil

  if limit == nil or reading == nil then
    return
  end

  local isPast = limits.isPast(reading, limit)
  local wasPast = app.isPast[card.id] == true
  app.isPast[card.id] = isPast

  if isPast == wasPast then
    return
  end

  local value = text.value(reading.value, reading.unit, model.decimals)
  local message = noctalia.tr(if isPast then "warn.past" else "warn.back", { value = value })
  local send = if isPast and limit == "critical" then noctalia.notifyError else noctalia.notify
  send(cardlib.title(card), message)
end

return table.freeze(M)
