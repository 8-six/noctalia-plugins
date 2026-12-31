--!strict
-- The page of the tools: which program each page needs, where it comes from, and the ways to get one that is missing.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local rows = require("../ui/rows.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tools = require("../lib/tools.luau")
local views = require("./view.luau")

local ROW, WAY = 42, 52
local BUTTON, GO = 80, 14
local WORDS = 0.55 -- of the width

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

  return table.concat(parts, ", ")
end

local function toolItem(view: views.View, tool: tools.Tool, width: number): rows.Item
  local isThere = sessions.has(view.session, tool.id)
  local color = if isThere or tool.isOptional then nil else "error"
  local words = if isThere then describe(view.session, tool) else noctalia.tr(`tools.{tool.id}.without`)
  local room = width - style.text(BUTTON)

  local function open()
    view.openTool(tool.id)
  end

  return rows.item(`tool:{tool.id}`, style.text(ROW), {
    ui.column({ key = "words", align = "start" }, {
      label.value(tool.id, { key = "name", maxWidth = room }),
      label.quiet(words, { key = "from", color = color, maxWidth = room }),
    }),
    kit.space(),
    if isThere
      then ui.glyph({ key = "go", name = "chevron-right", size = GO, color = "on_surface_variant" })
      else kit.button({ key = "get", text = noctalia.tr("tools.get"), onClick = open }),
  }, false, open)
end

function M.draw(view: views.View): { views.Part }
  local items: { rows.Item } = {}

  for i, tool in tools.ALL do
    items[i] = toolItem(view, tool, view.width)
  end

  return { { key = "tools", children = { rows.list("list", view.width, view.height, items) } } }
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
    actions[1] = label.quiet(noctalia.tr("ways.used"), { key = "used" })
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

  return ui.row({ key = way, minHeight = style.text(WAY), gap = style.SPACE.sm, align = "center" }, {
    ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr(`ways.{way}.title`), { key = "name", maxWidth = words }),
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

local function working(view: views.View, work: sessions.Work): views.Part
  return {
    key = "work",
    children = {
      kit.title(noctalia.tr(`work.{work.step}`, { tool = work.tool }), view.width, nil, {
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
      label.quiet(work.line, { key = "line", maxWidth = view.width, visible = work.line ~= "" }),
    },
  }
end

local function has(tool: tools.Tool, way: sessions.Way): boolean
  if way == "container" then
    return tool.image ~= nil
  end

  return way ~= "download" or tools.canDownload(tool)
end

-- The ways to have one tool. It stands in for a page that cannot work without it too.
function M.ways(view: views.View, tool: tools.Tool): { views.Part }
  local parts: { views.Part } = {}
  local children: { UiNode } = {}

  if not sessions.has(view.session, tool.id) then
    children[1] = kit.note("needed", noctalia.tr(`tools.{tool.id}.needed`), view.width)
  end

  for _, way in WAYS do
    if has(tool, way) then
      table.insert(children, wayRow(view, tool, way, view.width))
    end
  end

  table.insert(children, pathField(view, tool))

  if view.session.work then
    parts[1] = working(view, view.session.work)
  end

  table.insert(parts, { key = "ways", children = children, gap = style.GAP.icon })

  return parts
end

return table.freeze(M)
