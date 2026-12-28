--!strict
-- The cards with the settings at hand and with the way to the pages. The rest is in the page of settings.

local line = require("./line.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")
local views = require("./view.luau")

local M = {}

-- nil for headphones without any of them.
function M.connection(view: views.View): UiNode?
  local room = style.inside(view.width)
  local lines: { UiNode } = {}

  local function toggle(key: string, glyph: string)
    local value = views.value(view, key)

    if value ~= nil then
      table.insert(
        lines,
        line.toggle(key, glyph, noctalia.tr(`setting.{key}`), noctalia.tr(`detail.{key}`), value, room, function(isOn)
          view.change(key, isOn)
        end)
      )
    end
  end

  toggle("ldac", "badge-hd")
  toggle("game", "device-gamepad-2")
  toggle("two_devices", "devices")

  if #lines == 0 then
    return nil
  end

  return style.card({ key = "connection" }, { title.draw(noctalia.tr("connection")), line.list(lines) })
end

-- nil when there is no page to open.
function M.pages(view: views.View): UiNode?
  local curve = view.current.state.equalizer
  local room = style.inside(view.width)
  local lines: { UiNode } = {}

  if curve then
    table.insert(
      lines,
      line.link(
        "equalizer",
        "adjustments-horizontal",
        noctalia.tr("page.equalizer"),
        text.preset(curve),
        room,
        function()
          view.show("equalizer")
        end
      )
    )
  end

  if #view.current.features.keys > 0 then
    local kind = if text.isEarbuds(view.current) then "touches" else "buttons"

    table.insert(
      lines,
      line.link("keys", "hand-click", noctalia.tr(`page.{kind}`), noctalia.tr(`detail.{kind}`), room, function()
        view.show("keys")
      end)
    )
  end

  return if #lines > 0 then style.card({ key = "pages" }, { line.list(lines) }) else nil
end

return table.freeze(M)
