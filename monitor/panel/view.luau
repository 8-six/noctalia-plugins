--!strict
-- What a layout draws: the last sample, without the parts that the settings hide.

local client = require("../lib/client.luau")
local histories = require("../lib/history.luau")
local sample = require("../lib/sample.luau")

export type View = {
  snapshot: sample.Snapshot,
  current: sample.Sample,
  history: histories.History,
  icons: { [string]: string? },
  hasNetwork: boolean,
  hasDisks: boolean,
}

local M = {}

function M.of(snapshot: sample.Snapshot, current: sample.Sample): View
  local shown = table.clone(current)

  if noctalia.getConfig("show_graphics") == false then
    shown.graphics = nil
  end

  return {
    snapshot = snapshot,
    current = shown,
    history = client.history(),
    icons = client.icons(),
    hasNetwork = noctalia.getConfig("show_network") ~= false,
    hasDisks = noctalia.getConfig("show_disks") ~= false and #current.disks.mounts > 0,
  }
end

return table.freeze(M)
