--!strict
-- [[panel]] The total, and a button that starts over.

local counter = require("./lib/counter.luau")
local tokens = require("./lib/tokens.luau")

local function reset()
  counter.add(-counter.read())
end

local function draw()
  panel.render(ui.column({ gap = tokens.SPACE.md, align = "stretch" }, {
    ui.label({ text = noctalia.tr("title"), fontSize = tokens.TYPE.title, fontWeight = "bold" }),
    ui.label({ text = noctalia.trp("clicks", counter.read()), color = "on_surface_variant" }),
    ui.button({
      text = noctalia.tr("reset"),
      glyph = "refresh",
      variant = "secondary",
      controlSize = "md",
      onClick = reset,
    }),
  }))
end

function onOpen()
  draw()
end

noctalia.state.watch(counter.KEY, draw)
