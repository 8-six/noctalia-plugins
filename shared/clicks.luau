--!strict
-- Tells a double click: the host only reports single ones.

export type Clicks = { id: string?, atMs: number }

local DOUBLE_MS = 400

local M = {}

function M.new(): Clicks
  return { atMs = 0 }
end

-- Whether this click on `id` is the second of two. A third one starts over.
function M.isDouble(self: Clicks, id: string, nowMs: number): boolean
  local isDouble = self.id == id and nowMs - self.atMs <= DOUBLE_MS
  self.id, self.atMs = if isDouble then nil else id, nowMs

  return isDouble
end

return table.freeze(M)
