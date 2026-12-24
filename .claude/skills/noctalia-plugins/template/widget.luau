--!strict
-- [[widget]] A left click counts, a right click opens the panel.

local counter = require("./lib/counter.luau")

local PANEL_ID = "8-six/__NAME__:panel"

local function paint()
  local count = counter.read()
  local children = { ui.glyph({ name = "puzzle", size = 14 }) }

  if noctalia.getConfig("show_count") ~= false then
    table.insert(children, ui.label({ text = tostring(count) }))
  end

  barWidget.render(ui.row({ gap = 6, align = "center" }, children))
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
