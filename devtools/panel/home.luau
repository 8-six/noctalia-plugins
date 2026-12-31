--!strict
-- The first page of the panel: the traffic, the browsers, and the tools with what each has to tell.

local flows = require("../lib/flows.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local profiles = require("./profiles.luau")
local rows = require("../ui/rows.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tools = require("../lib/tools.luau")
local views = require("./view.luau")

local LAST = 3 -- requests
local MOST_PROFILES = 4
local LEAST_PROFILES, PROFILE = 1, 40
local TOOLS, LEAST_TOOLS = 7, 3
local ROW, GLYPH, GO, NAME = 34, 16, 14, 120
local COLUMNS: { rows.Column } = {
  { width = 44, isMono = true, isQuiet = true },
  { width = 0, isMono = true },
  { width = 34, isMono = true, isEnd = true },
}

type Tool = { page: views.Page, glyph: string, state: string }

local M = {}

local function counted(view: views.View): string
  local capture = view.session.capture

  if capture.state ~= "on" then
    return noctalia.tr(`capture.state.{capture.state}`)
  end

  local errors = flows.errors(view.flows)
  local words = noctalia.trp("home.requests", capture.count)

  return if errors > 0 then `{words}, {noctalia.trp("home.errors", errors)}` else words
end

local function trafficButtons(view: views.View): { UiNode }
  local capture = view.session.capture

  if view.session.isReady and not sessions.has(view.session, "mitmproxy") then
    return {
      kit.button({
        key = "get",
        text = noctalia.tr("home.get", { tool = "mitmproxy" }),
        onClick = function()
          view.openTool("mitmproxy")
        end,
      }),
    }
  end

  local buttons = {
    kit.button({
      key = "see",
      text = noctalia.tr("home.see"),
      variant = if capture.state == "on" then "primary" else "outline",
      onClick = function()
        view.show("traffic")
      end,
    }),
  }

  if capture.state ~= "on" then
    table.insert(
      buttons,
      1,
      kit.button({
        key = "start",
        text = noctalia.tr("capture.start"),
        variant = "primary",
        isEnabled = capture.state == "off",
        onClick = function()
          view.send("start")
        end,
      })
    )

    return buttons
  end

  local word = if capture.isRecording then "pause" else "record"
  table.insert(
    buttons,
    kit.button({
      key = word,
      text = noctalia.tr(`capture.{word}`),
      onClick = function()
        view.send("record", if capture.isRecording then "off" else "on")
      end,
    })
  )
  table.insert(
    buttons,
    kit.button({
      key = "stop",
      text = noctalia.tr("capture.stop"),
      onClick = function()
        view.send("stop")
      end,
    })
  )

  return buttons
end

local function trafficPart(view: views.View): views.Part
  local children = { kit.title(noctalia.tr("pages.traffic"), view.width, counted(view)) }
  local columns = rows.fit(COLUMNS, view.width)
  local items: { rows.Item } = {}

  for i = math.max(1, #view.flows - LAST + 1), #view.flows do
    local flow = view.flows[i]
    table.insert(
      items,
      rows.row(
        `flow{flow.number}`,
        columns,
        { { words = flow.method }, { words = flow.path }, { words = text.status(flow), color = text.color(flow) } },
        false
      )
    )
  end

  if #items > 0 then
    table.insert(children, rows.list("last", view.width, rows.heightOf(items), items))
  end

  table.insert(children, kit.row("buttons", trafficButtons(view)))

  return { key = "traffic", children = children, gap = style.SPACE.sm }
end

local function browsersPart(view: views.View, most: number): views.Part
  local first = view.session.browsers[1]
  local ending: { UiNode } = {}

  if first then
    ending[1] = kit.button({
      key = "clean",
      text = noctalia.tr("home.clean", { name = first.name }),
      tooltip = noctalia.tr(if view.state.isCapturing then "home.captured" else "home.direct"),
      onClick = function()
        view.send("open", `{first.id} {if view.state.isCapturing then "capture" else "direct"}`)
      end,
    })
  end

  table.insert(
    ending,
    kit.icon("all", "chevron-right", noctalia.tr("home.browsers"), function()
      view.show("browsers")
    end)
  )

  local children = { kit.title(noctalia.tr("pages.browsers"), view.width, nil, ending) }

  -- The ones that wait for an answer come first.
  for _, isAsking in { true, false } do
    for _, profile in view.session.profiles do
      if #children <= most and (profile.state == "asking") == isAsking then
        table.insert(children, profiles.line(view, profile, view.width))
      end
    end
  end

  return { key = "browsers", children = children, gap = style.GAP.icon }
end

local function answering(view: views.View): string
  local tried, good = 0, 0

  for _, result in view.session.proxies do
    if not result.isTrying then
      tried += 1
      good += if result.problem then 0 else 1
    end
  end

  if tried == 0 then
    return if #view.state.proxies > 0 then tostring(#view.state.proxies) else ""
  end

  return noctalia.tr("home.answering", { good = good, all = tried })
end

local function running(view: views.View): string
  local all = view.session.containers
  local count = 0

  for _, own in if all then all.list else {} do
    count += if own.state == "running" then 1 else 0
  end

  return if count > 0 then noctalia.trp("home.running", count) else ""
end

local function missing(view: views.View): string
  local names: { string } = {}

  for _, tool in tools.ALL do
    if view.session.isReady and not tool.isOptional and not sessions.has(view.session, tool.id) then
      table.insert(names, tool.id)
    end
  end

  return if #names > 0 then noctalia.tr("home.missing", { names = table.concat(names, ", ") }) else ""
end

local function toolRow(view: views.View, tool: Tool): rows.Item
  return rows.item(
    `tool:{tool.page}`,
    style.text(ROW),
    {
      ui.glyph({ key = "glyph", name = tool.glyph, size = GLYPH, color = "on_surface_variant" }),
      label.value(noctalia.tr(`pages.{tool.page}`), { key = "name" }),
      kit.space(),
      label.quiet(tool.state, { key = "state", maxWidth = view.width - style.text(NAME) - GLYPH - GO }),
      ui.glyph({ key = "go", name = "chevron-right", size = GO, color = "on_surface_variant" }),
    },
    false,
    function()
      view.show(tool.page)
    end
  )
end

local function toolsPart(view: views.View, most: number): views.Part
  local saved = #view.state.book.requests
  local list: { Tool } = {
    { page = "client", glyph = "send", state = if saved > 0 then noctalia.trp("home.saved", saved) else "" },
    { page = "host", glyph = "world-search", state = if view.session.host then view.session.host.name else "" },
    { page = "converter", glyph = "transform", state = "" },
    { page = "proxies", glyph = "route", state = answering(view) },
    { page = "ports", glyph = "plug", state = "" },
    { page = "containers", glyph = "box", state = running(view) },
    { page = "tools", glyph = "download", state = missing(view) },
  }
  local items: { rows.Item } = {}

  for i, tool in list do
    items[i] = toolRow(view, tool)
  end

  return { key = "tools", children = { rows.list("list", view.width, most, items) } }
end

function M.draw(view: views.View): { views.Part }
  local taken = 2 * view.between + 3 * style.CONTROL.sm + rows.lines(LAST) + 2 * style.SPACE.sm
  local rest, line = view.height - taken, style.text(PROFILE) + style.GAP.icon
  local full = TOOLS * style.text(ROW)

  -- On a small screen there are fewer profiles, since their page has all of them, and then the tools scroll.
  local count = math.min(#view.session.profiles, math.clamp((rest - full) // line, LEAST_PROFILES, MOST_PROFILES))
  local most = math.max(LEAST_TOOLS * style.text(ROW), rest - count * line)

  return { trafficPart(view), browsersPart(view, count), toolsPart(view, most) }
end

return table.freeze(M)
