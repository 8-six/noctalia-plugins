--!strict
-- The modes of noise control and their order.

local headset = require("./headset.luau")

type Noise = headset.Noise

local MODES: { headset.Mode } = { "anc", "transparency", "off" }
local SCENES = { "adaptive", "noise", "travel", "indoor", "wind" }

local M = { MODES = MODES }

function M.isMode(name: string): boolean
  return table.find(MODES :: { string }, name) ~= nil
end

function M.next(mode: headset.Mode): headset.Mode
  local position = table.find(MODES, mode) or 0

  return MODES[position % #MODES + 1]
end

-- The kinds of noise cancelling that the headphones have, in the order of the panel.
function M.scenes(features: headset.Features): { string }
  local scenes: { string } = {}

  for _, scene in SCENES do
    if features.scenes[scene] then
      table.insert(scenes, scene)
    end
  end

  return scenes
end

-- Noise cancelling comes back as it was. The headphones only remember the mode.
function M.withScene(wanted: Noise, last: Noise?): Noise
  return if wanted.mode == "anc" and wanted.scene == nil and last then last else wanted
end

return table.freeze(M)
