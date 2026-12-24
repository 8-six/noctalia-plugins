--!strict
-- The text to paste into a report of a problem. It leaves out the address, which identifies the headphones.

local headset = require("./headset.luau")

local ADDRESS = "%x%x" .. string.rep("[:_]%x%x", 5) -- as in "02:00:00:00:00:01" and in the paths of BlueZ

local M = {}

function M.text(current: headset.Headset, version: string): string
  local state: any = table.clone(current.state)
  state.battery = nil

  local report = table.concat({
    `plugin: {version}`,
    `headphones: {current.name}`,
    `status: {current.status}`,
    `problem: {current.error or "none"}`,
    `state: {noctalia.json.encode(state) or ""}`,
  }, "\n")

  return (string.gsub(report, ADDRESS, "(address)"))
end

return table.freeze(M)
