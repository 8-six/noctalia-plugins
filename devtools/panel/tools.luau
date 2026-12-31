--!strict
-- The page of the tools: which program each page needs, where it comes from, and the ways to get one that is missing.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local link = require("../shared/link.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")
local tools = require("../lib/tools.luau")
local views = require("./view.luau")

local GLYPH, BIG_GLYPH = 18, 36
local ROW, WAY = 44, 56
local NAME, FROM, WORDS = 0.42, 0.34, 0.6 -- of the width
local GLYPHS: { [string]: string } =
  { container = "box", download = "download", system = "terminal-2", path = "file-search" }

local WAYS: { sessions.Way } = { "system", "container", "download", "path" }

local M = {}

local function describe(session: sessions.Session, tool: tools.Tool): string
  local state = session.tools[tool.id]
  local parts: { string } = {}

  if state.way then
    table.insert(parts, noctalia.tr(`ways.{state.way}.short`, { engine = text.engine(session) }))
  end

  if state.version then
    table.insert(parts, state.version)
  end

  return table.concat(parts, " · ")
end

local function toolRow(view: views.View, tool: tools.Tool, width: number): UiNode
  local isThere = sessions.has(view.session, tool.id)
  local bad = if tool.isOptional then "secondary" else "error"

  return ui.row({ key = tool.id, height = style.text(ROW), gap = style.GAP.block, align = "center" }, {
    ui.glyph({
      key = "mark",
      name = if isThere then "circle-check" elseif tool.isOptional then "info-circle" else "circle-x",
      size = GLYPH,
      color = if isThere then style.ON else bad,
    }),
    ui.column({ key = "words", width = width * NAME, gap = style.GAP.mark, align = "start" }, {
      label.value(tool.id, { key = "name", maxWidth = width * NAME }),
      label.quiet(noctalia.tr(`tools.{tool.id}.use`), { key = "use", maxWidth = width * NAME }),
    }),
    label.quiet(if isThere then describe(view.session, tool) else noctalia.tr(`tools.{tool.id}.without`), {
      key = "from",
      color = if isThere then nil else bad,
      maxWidth = width * FROM,
      maxLines = 2,
    }),
    kit.space(),
    if isThere
      then link.draw(`change:{tool.id}`, noctalia.tr("tools.change"), function()
        view.openTool(tool.id)
      end)
      else kit.button({
        key = "get",
        text = noctalia.tr("tools.get"),
        onClick = function()
          view.openTool(tool.id)
        end,
      }),
  })
end

local function group(view: views.View, key: string, list: { tools.Tool }, width: number): UiNode
  local room = style.inside(width)
  local children = {
    title.draw(noctalia.tr(`tools.{key}`), {
      label.quiet(noctalia.tr(`tools.{key}_detail`), { key = "detail", maxWidth = room * 0.7 }),
    }),
  }

  for _, tool in list do
    table.insert(children, toolRow(view, tool, room))
  end

  local card = style.card(key, children, style.GAP.icon)

  return card
end

function M.draw(view: views.View): UiNode
  local width = kit.scrolled(view.width)
  local there: { tools.Tool }, missing: { tools.Tool } = {}, {}

  for _, tool in tools.ALL do
    table.insert(if sessions.has(view.session, tool.id) then there else missing, tool)
  end

  local children: { UiNode } = {}

  if #there > 0 then
    table.insert(children, group(view, "ready", there, width))
  end

  if #missing > 0 then
    table.insert(children, group(view, "missing", missing, width))
  end

  table.insert(children, label.quiet(noctalia.tr("tools.folder"), { key = "folder", maxWidth = width }))

  return kit.scroll("tools", view.width, view.height, style.GAP.block, children)
end

type Offer = "use" | "remove" | "forget" | "pull" | "download" | "copy"

-- What can be done about a way that is not there yet.
local function firstStep(view: views.View, way: sessions.Way, install: string?): Offer?
  if way == "download" then
    return "download"
  elseif way == "container" and view.session.engine then
    return "pull"
  elseif way == "system" and install then
    return "copy"
  end

  return nil
end

local function offers(view: views.View, tool: tools.Tool, way: sessions.Way, install: string?): { Offer }
  local state = view.session.tools[tool.id]
  local list: { Offer } = {}

  if not table.find(state.ready, way) then
    list[1] = firstStep(view, way, install)
    return list
  end

  if state.way ~= way then
    table.insert(list, "use" :: Offer)
  end

  if way == "path" then
    table.insert(list, "forget" :: Offer)
  elseif way ~= "system" then
    table.insert(list, "remove" :: Offer)
  end

  return list
end

local function act(view: views.View, offer: Offer, tool: tools.Tool, way: sessions.Way, install: string?)
  if offer == "copy" then
    noctalia.copyToClipboard(install or "", "text/plain")
  elseif offer == "forget" then
    view.send("point", tool.id)
  elseif offer == "use" or offer == "remove" then
    view.send(offer, `{tool.id} {way}`)
  else
    view.send("get", `{tool.id} {way}`)
  end
end

local function wayDetail(view: views.View, tool: tools.Tool, way: sessions.Way, install: string?): string
  local engine = view.session.engine

  if way == "container" and engine == nil then
    return noctalia.tr("ways.container.no_engine")
  elseif way == "system" and install then
    return install
  end

  return noctalia.tr(`ways.{way}.detail`, {
    engine = text.engine(view.session),
    image = tool.image or "",
    path = view.session.tools[tool.id].path or noctalia.tr("ways.path.none"),
  })
end

-- One way to have a tool, with the button for what it needs next. Without the tool, the container is the first choice.
local function wayRow(view: views.View, tool: tools.Tool, way: sessions.Way, width: number): UiNode
  local state = view.session.tools[tool.id]
  local isUsed = state.way == way
  local install = tools.install(tool, noctalia.commandExists)
  local words = width * WORDS
  local actions: { UiNode } = {}

  if isUsed then
    actions[1] = label.quiet(noctalia.tr("ways.used"), { key = "used", color = style.ON })
  end

  for _, offer in offers(view, tool, way, install) do
    table.insert(
      actions,
      kit.button({
        key = offer,
        text = noctalia.tr(`offers.{offer}`),
        variant = if offer == "use" or (offer == "pull" and state.way == nil) then "primary" else "outline",
        isEnabled = view.session.work == nil,
        onClick = function()
          act(view, offer, tool, way, install)
        end,
      })
    )
  end

  return ui.row({ key = way, minHeight = style.text(WAY), gap = style.GAP.card, align = "center" }, {
    ui.glyph({
      key = "glyph",
      name = GLYPHS[way],
      size = GLYPH,
      color = if isUsed then "primary" else "on_surface_variant",
    }),
    ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr(`ways.{way}.title`), { key = "name", fontWeight = "semibold", maxWidth = words }),
      label.quiet(wayDetail(view, tool, way, install), { key = "detail", maxWidth = words, maxLines = 2 }),
    }),
    kit.space(),
    kit.row("actions", actions),
  })
end

local function pathField(view: views.View, tool: tools.Tool): UiNode
  return kit.row("point", {
    ui.input({
      key = "path",
      placeholder = noctalia.tr("ways.path.example", { name = tool.command }),
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(typed)
        view.state.path = typed
      end,
    }),
    kit.button({
      key = "set",
      text = noctalia.tr("ways.set"),
      onClick = function()
        if string.find(view.state.path, "^/%S") then
          view.send("point", `{tool.id} {noctalia.string.trim(view.state.path)}`)
        end
      end,
    }),
  })
end

local function working(view: views.View, work: sessions.Work, width: number): UiNode
  return style.card("work", {
    title.draw(noctalia.tr(`work.{work.step}`, { tool = work.tool }), {
      kit.button({
        key = "cancel",
        text = noctalia.tr("cancel"),
        isEnabled = work.step == "download",
        onClick = function()
          view.send("cancel")
        end,
      }),
    }),
    ui.progress({ key = "progress", progress = work.share or 0, visible = work.share ~= nil }),
    label.quiet(work.line, { key = "line", maxWidth = style.inside(width), visible = work.line ~= "" }),
  })
end

local function has(tool: tools.Tool, way: sessions.Way): boolean
  if way == "container" then
    return tool.image ~= nil
  end

  return way ~= "download" or tools.canDownload(tool)
end

-- The ways to have one tool. It stands in for a page that cannot work without it too.
function M.ways(view: views.View, tool: tools.Tool): UiNode
  local width = kit.scrolled(view.width)
  local room = style.inside(width)
  local isThere = sessions.has(view.session, tool.id)
  local children: { UiNode } = {}
  local rows: { UiNode } = {}

  if not isThere then
    table.insert(
      children,
      ui.column({ key = "top", gap = style.GAP.icon, paddingV = style.GAP.card, align = "center" }, {
        ui.glyph({ key = "glyph", name = "plug-connected-x", size = BIG_GLYPH, color = "on_surface_variant" }),
        label.value(noctalia.tr(`tools.{tool.id}.needed`), {
          key = "title",
          fontSize = style.TYPE.title,
          fontWeight = "semibold",
          maxWidth = width,
        }),
        label.quiet(noctalia.tr("ways.choose"), { key = "detail", maxWidth = width }),
      })
    )
  end

  if view.session.work then
    table.insert(children, working(view, view.session.work, width))
  end

  for _, way in WAYS do
    if has(tool, way) then
      table.insert(rows, wayRow(view, tool, way, room))
      table.insert(rows, ui.separator({ key = `line{way}` }))
    end
  end

  table.insert(rows, pathField(view, tool))
  local card = style.card("ways", rows, style.GAP.icon)
  table.insert(children, card)

  return kit.scroll("ways", view.width, view.height, style.GAP.block, children)
end

return table.freeze(M)
