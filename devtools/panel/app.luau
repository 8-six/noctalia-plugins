--!strict
-- What the panel and the windows have in common: the top, the page that shows, and what it does when it opens and
-- closes. The panel starts at "home" and is as high as what it shows. A window has one page and the size of the manifest.

local actions = require("./actions.luau")
local book = require("./book.luau")
local browsers = require("./browsers.luau")
local client = require("../lib/client.luau")
local containers = require("./containers.luau")
local converter = require("./converter.luau")
local cookies = require("./cookies.luau")
local files = require("../lib/files.luau")
local form = require("./form.luau")
local header = require("../shared/header.luau")
local home = require("./home.luau")
local host = require("./host.luau")
local http = require("./client.luau")
local keys = require("../lib/keys.luau")
local lit = require("../shared/lit.luau")
local live = require("./live.luau")
local mirror = require("../shared/mirror.luau")
local notice = require("./notice.luau")
local ports = require("./ports.luau")
local profiles = require("../lib/profiles.luau")
local proxies = require("./proxies.luau")
local screen = require("../shared/screen.luau")
local sessions = require("../lib/session.luau")
local states = require("./state.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local tools = require("../lib/tools.luau")
local toolsPage = require("./tools.luau")
local traffic = require("./traffic.luau")
local views = require("./view.luau")

-- Without a height, a window goes from the top of the screen to its bottom.
export type Frame = { page: views.Page, width: number, height: number? }
export type Controller = {
  open: (context: string?) -> (),
  leave: () -> (),
  follow: () -> (), -- after a change of the configuration
  key: (chord: string, isPressed: boolean) -> (),
}

local MARGIN = 72 -- what the bar and the gaps leave out of a window that fills the screen
local NOTICE = 96
local HANDED_MS = 3000 -- a request that was handed over longer ago is of another time

local WIDE: { views.Page } = { "traffic", "client" } -- too much for the panel, so only windows

-- Without this tool, the page has nothing to show.
local NEEDED: { [views.Page]: string? } =
  { traffic = "mitmproxy", client = "curl", host = "python", proxies = "curl", ports = "iproute2" }
-- What the service has to look at when a page is shown.
local LOOKS: { [views.Page]: client.Op? } =
  { home = "containers", tools = "look", ports = "computer", containers = "containers" }
-- The pages that need nothing but the view.
local PLAIN: { [views.Page]: ((view: views.View) -> { views.Part })? } = {
  home = home.draw,
  converter = converter.draw,
  host = host.draw,
  proxies = proxies.draw,
  ports = ports.draw,
  containers = containers.draw,
  tools = toolsPage.draw,
}
local PAGES: { [string]: views.Page? } = {
  browsers = "browsers",
  traffic = "traffic",
  client = "client",
  host = "host",
  converter = "converter",
  proxies = "proxies",
  ports = "ports",
  containers = "containers",
  tools = "tools",
}

local M = {}

local function openWindow(page: views.Page)
  if not noctalia.state.get(keys.open(page)) then
    noctalia.togglePanel(keys.window(page))
  end
end

local function hasWindow(page: views.Page): boolean
  return table.find(keys.WINDOWS, page :: string) ~= nil
end

local function load(state: views.State)
  states.forget()
  states.readRules(state)
  book.load(state)
  live.load(state)
  converter.load(state)
  proxies.load(state)
end

-- The name of a page inside a page, whose arrow goes back.
local function innerName(state: views.State, session: sessions.Session): string?
  if state.tool then
    return state.tool
  elseif state.rule then
    return noctalia.tr("rules.form")
  elseif state.proxyForm then
    return noctalia.tr("proxies.form.title")
  elseif state.form then
    return noctalia.tr("form.title")
  elseif state.cookiesOf then
    local profile = sessions.profile(session, state.cookiesOf)
    return noctalia.tr("cookies.title", { name = if profile then profile.name else "" })
  end

  return nil
end

local function leaveInner(state: views.State)
  state.tool, state.form, state.cookiesOf, state.rule, state.proxyForm = nil, nil, nil, nil, nil
  state.discarding, state.note = nil, nil
end

local function saveProfile(state: views.State, opens: boolean)
  local profile = state.form

  if profile == nil then
    return
  end

  state.mistake = profiles.mistake(profile)

  if state.mistake == nil then
    storage.write(files.FORM, { profile = profile, opens = opens, isNew = state.isNew })
    client.send("save")
    state.form = nil
  end
end

-- The parts of a page: a card for each in the panel, and a line between them in a window.
local function framed(parts: { views.Part }, isWindow: boolean): { UiNode }
  local nodes: { UiNode } = {}

  for i, part in parts do
    if not isWindow then
      table.insert(nodes, style.card(part.key, part.children, part.gap, part.accent))
      continue
    elseif i > 1 then
      table.insert(nodes, ui.separator({ key = `over{part.key}` }))
    end

    table.insert(
      nodes,
      ui.column({ key = part.key, gap = part.gap or style.GAP.block, align = "stretch" }, part.children)
    )
  end

  return nodes
end

function M.new(frame: Frame): Controller
  local state = states.new()
  local isWindow = frame.page ~= "home"
  local outer = frame.width - 2 * tokens.PANEL_PADDING
  local isOpen = false
  local handedAt = 0
  state.page = frame.page

  local draw: () -> ()

  local ruleActions = actions.ofRules(state, function()
    draw()
  end)
  local clientActions = actions.ofClient(state, function()
    draw()
  end)

  local function closeLog()
    if state.container then
      state.container, state.log = nil, {}
      client.send("log")
    end
  end

  local function show(page: views.Page)
    if not isWindow and table.find(WIDE, page) then
      openWindow(page)
      panel.close()
      return
    end

    leaveInner(state)
    closeLog()
    state.page, state.isCopying, state.choosing = page, false, nil
    local look = LOOKS[page]

    if look then
      client.send(look)
    end

    draw()
  end

  local function back()
    if innerName(state, client.session()) then
      leaveInner(state)
      draw()
    elseif not isWindow then
      show("home")
    end
  end

  local function editProfile(id: string)
    state.form = profiles.find(profiles.list(storage.read(files.PROFILES)), id)
    state.mistake, state.isNew = nil, false
    draw()
  end

  -- Of the pages that have more than the view to work with.
  local function deep(view: views.View): { views.Part }
    if state.page == "client" then
      return if state.wire == "http" then http.draw(view, clientActions) else live.draw(view)
    elseif state.page == "traffic" then
      return traffic.draw(view, actions.ofTraffic(state, ruleActions, draw, openWindow), ruleActions)
    elseif state.form then
      local own = form.draw(view, function(opens)
        saveProfile(state, opens)
        draw()
      end)

      return { own }
    elseif state.cookiesOf then
      return cookies.draw(view)
    end

    return browsers.draw(view, editProfile)
  end

  local function neededTool(session: sessions.Session): string?
    local needed = if state.page == "client" and state.wire ~= "http" then "python" else NEEDED[state.page]

    return if needed and session.isReady and not sessions.has(session, needed) then needed else nil
  end

  local function parts(view: views.View): { views.Part }
    local tool = state.tool or neededTool(view.session)
    local plain = PLAIN[state.page]

    if tool then
      return toolsPage.ways(view, tools.find(tool) :: tools.Tool)
    end

    return if plain then plain(view) else deep(view)
  end

  -- What belongs to the page that is shown, then what belongs to the panel.
  local function buttons(view: views.View): { UiNode }
    local list: { UiNode } = {}
    local look = LOOKS[state.page]

    local function add(key: string, glyph: string, onClick: () -> ())
      table.insert(list, header.button(key, glyph, noctalia.tr(`header.{key}`), onClick))
    end

    if innerName(state, view.session) == nil then
      if state.page == "traffic" then
        list = traffic.buttons(view)
      elseif state.page == "client" then
        list = { live.wires(view) }
      elseif look and state.page ~= "home" then
        add("refresh", "refresh", function()
          client.send(look)
        end)
      end

      if not isWindow and hasWindow(state.page) then
        add("window", "external-link", function()
          openWindow(state.page)
          panel.close()
        end)
      end
    end

    if isWindow then
      add("close", "x", panel.close)
    elseif state.page == "home" then
      add("settings", "settings", noctalia.openSettings)
    end

    return list
  end

  local function top(view: views.View): UiNode
    local inner = innerName(state, view.session)
    local name = noctalia.tr(`pages.{state.page}`)

    if inner or (not isWindow and state.page ~= "home") then
      return header.page(inner or name, back, buttons(view))
    end

    local detail = if state.page == "traffic" then text.capture(view.session) else ""

    return header.home(name, detail, outer, buttons(view))
  end

  local function roomFor(): number
    local scale = style.uiScale()
    local chrome = 2 * tokens.PANEL_PADDING + tokens.CONTROL.sm + style.GAP.block

    if isWindow then
      return (frame.height or (screen.size(scale).height - MARGIN / scale)) - chrome
    end

    return screen.room(scale).height - chrome - 2 * style.GAP.card
  end

  function draw()
    if not isOpen then
      return
    end

    local session = client.session()
    local problem = session.problem
    local view: views.View = {
      session = session,
      flows = client.flows(),
      state = state,
      width = if isWindow then outer else style.inside(outer),
      height = roomFor(),
      between = if isWindow then 2 * style.GAP.block + 1 else 2 * style.GAP.card + style.GAP.block,
      send = client.send,
      update = function(change)
        local before = state.cookiesOf
        change(state)

        if state.cookiesOf ~= before then
          states.readCookies(state)
        end

        states.follow(state, draw)
        draw()
      end,
      show = show,
      openTool = function(tool)
        state.tool, state.path = tool, ""
        draw()
      end,
    }
    local shown: { views.Part } = {}

    if problem then
      view.height -= style.text(NOTICE) + view.between
      shown[1] = notice.draw(view, problem)
    end

    local page = parts(view)
    table.move(page, 1, #page, #shown + 1, shown)
    local nodes = framed(shown, isWindow)
    table.insert(nodes, 1, top(view))

    panel.render(ui.column({ key = "panel", gap = style.GAP.block, align = "stretch" }, nodes))
  end

  local function takeHanded()
    local at = tonumber(noctalia.state.get(keys.HANDED)) or 0

    if frame.page == "client" and at > handedAt and noctalia.nowMs() - at < HANDED_MS then
      handedAt = at
      actions.take(state)
    end
  end

  local controller: Controller = {
    open = function(context)
      isOpen = true
      noctalia.state.set(keys.open(frame.page), true)
      style.follow()
      lit.clear()
      load(state)
      takeHanded()
      show(PAGES[context or ""] or frame.page)
      states.follow(state, draw)
    end,
    leave = function()
      if isOpen and frame.page == "client" then
        book.keep(state)
        live.leave(state)
      end

      isOpen = false
      closeLog()
      converter.leave(state)
      noctalia.state.set(keys.open(frame.page), false)
    end,
    follow = function()
      style.follow()
      draw()
    end,
    key = function(_chord, isPressed)
      if isPressed then
        back()
      end
    end,
  }

  lit.start(draw)
  mirror.watch(keys.SESSION, function()
    if isOpen then
      states.follow(state, draw)
      states.readCookies(state)
      draw()
    end
  end)
  mirror.watch(keys.FLOWS, draw)
  -- Another window may have changed what this one read when it opened.
  mirror.watch(keys.COMMAND, function()
    local command = mirror.get(keys.COMMAND)

    if isOpen and type(command) == "table" and command.op == "proxies" then
      proxies.load(state)
      draw()
    end
  end)
  mirror.watch(keys.HANDED, function()
    if isOpen then
      takeHanded()
      draw()
    end
  end)

  return controller
end

return table.freeze(M)
