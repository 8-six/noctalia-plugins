--!strict
-- The pages: what is used all the time at the top, and what is about this computer at the bottom, over its address.

local label = require("../shared/label.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

type Entry = { page: views.Page, glyph: string }

local TOP: { Entry } = {
  { page = "capture", glyph = "broadcast" },
  { page = "browsers", glyph = "browser" },
  { page = "requests", glyph = "send" },
  { page = "host", glyph = "world-search" },
  { page = "converter", glyph = "transform" },
}
local BOTTOM: { Entry } = {
  { page = "proxies", glyph = "route" },
  { page = "computer", glyph = "device-desktop" },
  { page = "containers", glyph = "box" },
  { page = "tools", glyph = "download" },
}

local WIDTH, PADDING = 172, 8

local M = {}

-- Large text takes half of what it asks for: the pages need the rest.
function M.width(): number
  return (WIDTH + style.text(WIDTH)) // 2
end

local function openBrowsers(session: sessions.Session): number
  local count = 0

  for _, profile in session.profiles do
    if profile.state == "open" then
      count += 1
    end
  end

  return count
end

-- Beside the name, when there is something to count.
local function countOf(view: views.View, page: views.Page): number
  if page == "capture" then
    return view.session.capture.count
  end

  return if page == "browsers" then openBrowsers(view.session) else 0
end

local function item(view: views.View, entry: Entry, width: number): UiNode
  local isChosen = view.state.page == entry.page
  local count = countOf(view, entry.page)
  local name = noctalia.tr(`pages.{entry.page}`)

  return ui.button({
    key = entry.page,
    width = width,
    glyph = entry.glyph,
    text = if count > 0 then `{name} · {count}` else name,
    variant = "ghost",
    selected = isChosen,
    controlSize = "sm",
    fontSize = style.TYPE.caption,
    contentAlign = "start",
    onClick = function()
      view.show(entry.page)
    end,
  })
end

function M.draw(view: views.View): UiNode
  local width = M.width() - 2 * PADDING
  local children: { UiNode } = {}

  for _, entry in TOP do
    table.insert(children, item(view, entry, width))
  end

  table.insert(children, ui.spacer({ key = "space", flexGrow = 1 }))

  for _, entry in BOTTOM do
    table.insert(children, item(view, entry, width))
  end

  local address = view.session.address

  if address then
    table.insert(children, ui.separator({ key = "line" }))
    table.insert(
      children,
      ui.column({ key = "address", gap = style.GAP.mark, paddingH = PADDING, align = "start" }, {
        label.quiet(noctalia.tr("address"), { key = "name", fontSize = style.TYPE.mini }),
        label.value(
          address,
          { key = "value", fontFamily = style.FONT, fontSize = style.TYPE.dense, maxWidth = width - 2 * PADDING }
        ),
      })
    )
  end

  local node = style.card("sidebar", children, style.SPACE.xs)
  node.props.width, node.props.height, node.props.padding = M.width(), view.height, PADDING

  return node
end

return table.freeze(M)
