--!strict
-- Prefixed log. Never pass a secret, an authorization header or a request body here.

local PREFIX = "[grafana] "

local M = {}

function M.info(message: string)
  noctalia.log(`{PREFIX}{message}`)
end

function M.warn(message: string)
  noctalia.log(`{PREFIX}warning: {message}`)
end

function M.error(message: string)
  noctalia.log(`{PREFIX}error: {message}`)
end

return table.freeze(M)
