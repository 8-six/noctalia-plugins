--!strict
-- [[widget]] A left click counts, a right click opens the panel.

local counter = require("./lib/counter.luau")
local tokens = require("./lib/tokens.luau")

local PANEL_ID = "8-six/__NAME__:panel"

local function paint()
  local count = counter.read()
  local children = { ui.glyph({ name = "puzzle", size = tokens.TYPE.body }) }

  if noctalia.getConfig("show_count") ~= false then
    table.insert(children, ui.label({ text = tostring(count) }))
  end

  barWidget.render(ui.row({ gap = tokens.SPACE.xs, align = "center" }, children))
  barWidget.setTooltip(noctalia.trp("clicks", count))
end

function onClick()
  counter.add(1)
end

function onRightClick()
  noctalia.togglePanel(PANEL_ID)
end

noctalia.state.watch(counter.KEY, paint)
paint()
