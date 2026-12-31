--!strict
-- What a layout draws: the last sample, with its history and the icons.

local client = require("../lib/client.luau")
local histories = require("../lib/history.luau")
local sample = require("../lib/sample.luau")

export type View = {
  snapshot: sample.Snapshot,
  current: sample.Sample,
  history: histories.History,
  icons: { [string]: string? },
  hasDisks: boolean,
}

local M = {}

function M.of(snapshot: sample.Snapshot, current: sample.Sample): View
  return {
    snapshot = snapshot,
    current = current,
    history = client.history(),
    icons = client.icons(),
    hasDisks = #current.disks.mounts > 0,
  }
end

return table.freeze(M)
