--!strict
-- The log of one plugin, with its name in front. Never pass a secret, an authorization header or a request body here.

export type Log = {
  read info: (message: string) -> (),
  read warn: (message: string) -> (),
  read error: (message: string) -> (),
}

local M = {}

function M.new(plugin: string): Log
  local function writer(level: string): (string) -> ()
    return function(message)
      noctalia.log(`[{plugin}] {level}{message}`)
    end
  end

  return table.freeze({ info = writer(""), warn = writer("warning: "), error = writer("error: ") })
end

return table.freeze(M)
