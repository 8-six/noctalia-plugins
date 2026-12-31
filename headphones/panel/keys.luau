--!strict
-- The page with what each button or touch does.

local header = require("../shared/header.luau")
local line = require("./line.luau")
local picker = require("./picker.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

-- In the order of use. The daemon sorts them by name.
local FUNCTIONS = { "none", "play", "previous", "next", "volume_up", "volume_down", "noise", "game", "assistant" }

local M = {}

function M.draw(view: views.View): { UiNode }
  local current = view.current
  local room = style.inside(view.width)
  local names: { string } = {}
  local labels: { string } = {}

  for _, name in FUNCTIONS do
    if table.find(current.features.functions, name) then
      table.insert(names, name)
      table.insert(labels, noctalia.tr(`function.{name}`))
    end
  end

  local rows: { UiNode } = {}

  for i, slot in current.features.keys do
    rows[i] = picker.draw(
      slot,
      noctalia.tr(`slot.{slot}`),
      nil,
      labels,
      table.find(names, current.state.keys[slot] or ""),
      room,
      function(picked)
        view.change("key", { slot = slot, ["function"] = names[picked] })
      end
    )
  end

  local cards = {
    header.page(noctalia.tr(if text.isEarbuds(current) then "page.touches" else "page.buttons"), function()
      view.show("main")
    end, {}),
  }
  local hasTouch: boolean? = views.value(view, "touch")

  if hasTouch ~= nil then
    table.insert(
      cards,
      style.card({ key = "touch" }, {
        line.toggle(
          "touch",
          "hand-finger",
          noctalia.tr("setting.touch"),
          noctalia.tr("detail.touch"),
          hasTouch,
          room,
          function(isOn)
            view.change("touch", isOn)
          end
        ),
      })
    )
  end

  table.insert(cards, style.card({ key = "keys" }, { line.list(rows) }))

  return cards
end

return table.freeze(M)
