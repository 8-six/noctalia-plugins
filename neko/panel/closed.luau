--!strict
-- The panel while no room is open: choose a browser and start it.

local browsers = require("./browsers.luau")
local images = require("../lib/images.luau")
local label = require("../shared/label.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tile = require("./tile.luau")
local views = require("./view.luau")

local LINES = 2 -- of browsers; the page has them all
local MARK = 44

local M = {}

local function words(view: views.View): UiNode
  local room = view.width - MARK - style.SPACE.md - 2 * style.SPACE.xs
  local detail = noctalia.tr(if view.room.isLost then "closed.lost" else "closed.detail")

  return ui.row({ key = "stage", paddingH = style.SPACE.xs, gap = style.SPACE.md, align = "center" }, {
    tile.mark("cat", "on_surface_variant"),
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr("closed.title"), {
        key = "title",
        fontSize = style.TYPE.title,
        fontWeight = "bold",
        maxWidth = room,
      }),
      label.quiet(detail, { key = "detail", maxWidth = room, maxLines = 2 }),
    }),
  })
end

function M.draw(view: views.View): { UiNode }
  -- The chosen one is in sight even when it is not among the first.
  local count = LINES * browsers.COLUMNS

  for i, image in images.ALL do
    if image.id == view.picked and i > count then
      count = #images.ALL
    end
  end

  local children = {
    words(view),
    browsers.grid(view.picked, count, view.width, view.handlers.pick),
    ui.button({
      key = "start",
      glyph = "player-play",
      text = noctalia.tr("closed.start", { browser = text.image(view.picked) }),
      variant = "primary",
      contentAlign = "center",
      onClick = function()
        view.handlers.send("up", view.picked)
      end,
    }),
  }

  if count < #images.ALL then
    table.insert(
      children,
      3,
      ui.button({
        key = "more",
        text = noctalia.trp("closed.more", #images.ALL - count),
        variant = "ghost",
        controlSize = "sm",
        contentAlign = "center",
        fontSize = style.TYPE.dense,
        onClick = function()
          view.handlers.show("browsers")
        end,
      })
    )
  end

  return children
end

-- All of them. In a room that is open, choosing one changes to it.
function M.page(view: views.View): { UiNode }
  local isOpen = view.room.state == "on"
  local children = {
    browsers.grid(if isOpen then view.room.image else view.picked, #images.ALL, view.width, function(id)
      if isOpen and id ~= view.room.image then
        view.handlers.send("up", id)
      end

      view.handlers.pick(id)
      view.handlers.show(nil)
    end),
  }

  if isOpen then
    table.insert(
      children,
      1,
      label.quiet(noctalia.tr("closed.change"), { key = "warning", maxWidth = view.width, maxLines = 3 })
    )
  end

  return children
end

return table.freeze(M)
