--!strict
-- The data sources of a connection, asked for once and shared by the forms that query them.

local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Panel = context.Panel
export type Source = { uid: string, type: string?, name: string? }
type Known = { list: { Source }?, problem: string?, errorKind: string? }

local M = {}

local caches: { [Panel]: { [string]: Known } } = setmetatable({}, { __mode = "k" }) :: any

-- `list` is nil while it loads.
function M.of(self: Panel, connection: string): Known
  local cache = caches[self] or {}
  caches[self] = cache
  local known = cache[connection]

  if known then
    return known
  end

  local fresh: Known = {}
  cache[connection] = fresh

  context.send(self, "browse.datasources", { connection = connection }, function(reply: types.Reply)
    fresh.list = if reply.ok then util.asTable((reply :: any).datasources) else {}

    if not reply.ok then
      fresh.problem, fresh.errorKind = text.replyError(reply), reply.error
    end

    context.invalidate(self)
  end)

  return fresh
end

-- A form that opens asks again, in case the first answer was an error or is old.
function M.forget(self: Panel)
  caches[self] = nil
end

-- The uid behind a reference, which can also be a name.
function M.find(known: Known, reference: any): string?
  local wanted = if type(reference) == "table" then reference.uid else reference

  for _, source in known.list or {} do
    if source.uid == wanted or source.name == wanted then
      return source.uid
    end
  end

  return nil
end

function M.select(self: Panel, known: Known, selected: string?, onPick: (Source) -> ()): UiNode
  local options: { kit.Option } = {}
  local list: { Source } = known.list or {}

  for i, source in list do
    options[i] = { value = source.uid, label = source.name or source.uid }
  end

  local placeholder = noctalia.tr(if known.list then "query.pick_ds" else "card.loading")

  return kit.select("datasource", options, selected, placeholder, function(uid)
    for _, source in list do
      if source.uid == uid then
        onPick({ uid = uid, type = source.type })
      end
    end

    context.invalidate(self)
  end)
end

return table.freeze(M)
