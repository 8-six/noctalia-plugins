--!strict
-- The last value of keys in noctalia.state. The host copies the whole value each time it is asked, so what is drawn
-- again and again reads the copy kept here. It is shared: nobody may change it.

type Listener = () -> ()

local values: { [string]: any } = {}
local listeners: { [string]: { Listener }? } = {}

local M = {}

local function follow(key: string): { Listener }
  local known = listeners[key]

  if known then
    return known
  end

  local added: { Listener } = {}
  listeners[key] = added
  values[key] = noctalia.state.get(key)

  noctalia.state.watch(key, function(value)
    values[key] = value

    for _, listener in added do
      listener()
    end
  end)

  return added
end

function M.get(key: string): any
  follow(key)
  return values[key]
end

-- `onChange` runs once the new value can be read. A watcher of its own could run before that.
function M.watch(key: string, onChange: Listener)
  table.insert(follow(key), onChange)
end

return table.freeze(M)
