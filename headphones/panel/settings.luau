--!strict
-- The card with the settings at hand. The rest is in their own pages.

local line = require("./line.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local M = {}

function M.draw(view: views.View): UiNode
  local state = view.current.state
  local room = view.width - 2 * style.SPACE.lg
  local children: { UiNode } = {}

  local function toggle(key: string, glyph: string)
    local value = views.value(view, key)

    if value ~= nil then
      table.insert(
        children,
        line.toggle(key, glyph, noctalia.tr(`setting.{key}`), noctalia.tr(`detail.{key}`), value, room, function(isOn)
          view.change(key, isOn)
        end)
      )
    end
  end

  toggle("ldac", "badge-hd")
  toggle("game", "device-gamepad-2")
  toggle("two_devices", "devices")

  if #view.current.features.keys > 0 then
    local kind = if text.isEarbuds(view.current) then "touches" else "buttons"

    table.insert(
      children,
      line.link("keys", "hand-click", noctalia.tr(`page.{kind}`), noctalia.tr(`detail.{kind}`), room, function()
        view.show("keys")
      end)
    )
  end

  if state.equalizer then
    table.insert(
      children,
      line.link(
        "equalizer",
        "adjustments-horizontal",
        noctalia.tr("page.equalizer"),
        text.preset(state.equalizer),
        room,
        function()
          view.show("equalizer")
        end
      )
    )
  end

  return style.card("settings", children)
end

return table.freeze(M)
