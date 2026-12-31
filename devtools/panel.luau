--!strict
-- [[panel]] The workbench: the pages at the left, and the one that was chosen beside them.

local book = require("./panel/book.luau")
local browsers = require("./panel/browsers.luau")
local capture = require("./panel/capture.luau")
local client = require("./lib/client.luau")
local computer = require("./panel/computer.luau")
local containers = require("./panel/containers.luau")
local converter = require("./panel/converter.luau")
local cookies = require("./panel/cookies.luau")
local detail = require("./panel/detail.luau")
local files = require("./lib/files.luau")
local form = require("./panel/form.luau")
local header = require("./shared/header.luau")
local host = require("./panel/host.luau")
local http = require("./panel/client.luau")
local keys = require("./lib/keys.luau")
local lit = require("./shared/lit.luau")
local live = require("./panel/live.luau")
local mirror = require("./shared/mirror.luau")
local needs = require("./lib/needs.luau")
local notice = require("./panel/notice.luau")
local profiles = require("./lib/profiles.luau")
local proxies = require("./panel/proxies.luau")
local rules = require("./lib/rules.luau")
local rulesPart = require("./panel/rules.luau")
local screen = require("./shared/screen.luau")
local sessions = require("./lib/session.luau")
local sidebar = require("./panel/sidebar.luau")
local states = require("./panel/state.luau")
local storage = require("./shared/storage.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local tokens = require("./shared/tokens.luau")
local tools = require("./lib/tools.luau")
local toolsPage = require("./panel/tools.luau")
local views = require("./panel/view.luau")

local WIDTH = 960 - 2 * tokens.PANEL_PADDING -- of the manifest
local NOTICE = 84

-- Without this tool, the page has nothing to show.
local NEEDED: { [views.Page]: string? } =
  { capture = "mitmproxy", requests = "curl", host = "python", proxies = "curl", computer = "iproute2" }
-- What the service has to look at when a page is shown.
local LOOKS: { [views.Page]: client.Op? } = { tools = "look", computer = "computer", containers = "containers" }

local isOpen = false
local state = states.new()

local draw: () -> ()

local function update(change: (views.State) -> ())
  local before = state.cookiesOf
  change(state)

  if state.cookiesOf ~= before then
    states.readCookies(state)
  end

  states.follow(state, draw)
  draw()
end

local function openTool(tool: string?)
  state.tool, state.path = tool, ""
  draw()
end

local function show(page: views.Page)
  state.page, state.tool, state.form, state.cookiesOf, state.rule = page, nil, nil, nil, nil
  state.discarding, state.isCopying, state.note, state.proxyForm = nil, false, nil, nil

  if state.container then
    state.container, state.log = nil, {}
    client.send("log")
  end

  local look = LOOKS[page]

  if look then
    client.send(look)
  end

  draw()
end

local function editProfile(id: string)
  state.form = profiles.find(profiles.list(storage.read(files.PROFILES)), id)
  state.mistake, state.isNew = nil, false
  draw()
end

local function saveProfile(opens: boolean)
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

  draw()
end

-- A captured request goes to the HTTP client, to look like the browser of `target`.
local function openRequest(shown: views.Detail, target: string?)
  local request = detail.request(shown)
  request.target = target or ""
  book.open(state, request)
  show("requests")
end

local function editRule(rule: rules.Rule)
  state.section, state.rule, state.ruleMistake = "rules", table.clone(rule), nil
  draw()
end

local function keepRules()
  storage.write(files.RULES, state.rules)
  client.send("rules")
  draw()
end

local ruleActions: rulesPart.Actions = {
  edit = editRule,
  save = function()
    local rule = state.rule

    if rule == nil then
      return
    end

    state.ruleMistake = rules.mistake(rule)

    if state.ruleMistake then
      draw()
    else
      rules.save(state.rules, rule)
      state.rule = nil
      keepRules()
    end
  end,
  keep = keepRules,
}

local function newestChrome(session: sessions.Session): string?
  for _, target in session.targets do
    if string.find(target, "^chrome%d+$") then
      return target
    end
  end

  return nil
end

local captured: detail.Actions = {
  open = openRequest,
  trim = function(shown)
    openRequest(shown)
    book.trim(state)
    draw()
  end,
  compare = function(number)
    state.section, state.left, state.right, state.picking = "compare", number, nil, nil
    draw()
  end,
  rule = function(shown)
    editRule(rules.new("block", (string.match(shown.url, "^%a+://([^?#]+)") or shown.url)))
  end,
}

local actions: http.Actions = {
  send = function(times, together)
    book.send(state, times, together)
    draw()
  end,
  trim = function()
    book.trim(state)
    draw()
  end,
  drop = function(units)
    book.open(state, needs.without(state.book.draft, units))
    draw()
  end,
  save = function()
    book.save(state)
    draw()
  end,
  open = function(request)
    book.open(state, request)
    draw()
  end,
  remove = function(id)
    book.remove(state, id)
    draw()
  end,
  importClipboard = function()
    book.import(state, noctalia.clipboardText() or "")
    draw()
  end,
  importFile = function(path)
    noctalia.readFileAsync(noctalia.string.trim(path), function(content)
      book.import(state, content or "")
      draw()
    end)
  end,
  keep = function()
    book.keep(state)
  end,
  filled = function()
    return book.filled(state)
  end,
}

-- The pages that need nothing but the view.
local PLAIN: { [views.Page]: ((view: views.View) -> UiNode)? } = {
  converter = converter.draw,
  host = host.draw,
  proxies = proxies.draw,
  computer = computer.draw,
  containers = containers.draw,
  tools = toolsPage.draw,
}

local function isLive(): boolean
  return state.page == "requests" and state.wire ~= "http"
end

-- Of the pages that have something inside: a form, or another way to talk.
local function deep(view: views.View): UiNode
  if isLive() then
    return live.draw(view)
  elseif state.page == "requests" then
    return http.draw(view, actions)
  elseif state.form then
    return form.draw(view, saveProfile)
  elseif state.cookiesOf then
    return cookies.draw(view)
  end

  return browsers.draw(view, editProfile)
end

local function page(view: views.View): UiNode
  local session = view.session
  local needed = if isLive() then "python" else NEEDED[state.page]
  local plain = PLAIN[state.page]

  if state.tool == nil and needed and session.isReady and not sessions.has(session, needed) then
    return toolsPage.ways(view, tools.find(needed) :: tools.Tool)
  elseif state.tool then
    return toolsPage.ways(view, tools.find(state.tool) :: tools.Tool)
  elseif state.page == "capture" then
    captured.chrome = newestChrome(session)
    return capture.draw(view, captured, ruleActions)
  elseif plain then
    return plain(view)
  end

  return deep(view)
end

-- What belongs to the page that is shown, and the settings.
local function buttons(session: sessions.Session): { UiNode }
  local list: { UiNode } = {}
  local isOn = session.capture.state == "on"

  local function add(key: string, glyph: string, isEnabled: boolean, onClick: () -> ())
    table.insert(list, header.button(key, glyph, noctalia.tr(`header.{key}`), onClick, isEnabled))
  end

  if state.page == "capture" and state.tool == nil and state.rule == nil and sessions.has(session, "mitmproxy") then
    add("clear", "eraser", isOn and session.capture.count > 0, function()
      client.send("clear")
    end)
    add("har", "device-floppy", isOn and session.capture.count > 0, function()
      client.send("har")
    end)
    add("stop", "power", isOn, function()
      client.send("stop")
    end)
    add("pin", "pin", true, function()
      noctalia.togglePanel(keys.PINNED_ID)
      panel.close()
    end)
  end

  local look = LOOKS[state.page]

  if look and state.page ~= "tools" and state.tool == nil then
    add("refresh", "refresh", true, function()
      client.send(look)
    end)
  elseif state.page == "converter" and state.tool == nil then
    add("paste", "clipboard", true, function()
      converter.paste(state, noctalia.clipboardText() or "")
      draw()
    end)
  end

  add("settings", "settings", true, noctalia.openSettings)

  return list
end

-- The name of a page inside a page, whose arrow goes back.
local function inner(session: sessions.Session): string?
  if state.tool then
    return state.tool
  elseif state.page == "capture" and state.rule then
    return noctalia.tr("rules.form")
  elseif state.page == "proxies" and state.proxyForm then
    return noctalia.tr("proxies.form.title")
  elseif state.page == "browsers" and state.form then
    return noctalia.tr("form.title")
  elseif state.page == "browsers" and state.cookiesOf then
    local profile = sessions.profile(session, state.cookiesOf)
    return noctalia.tr("cookies.title", { name = if profile then profile.name else "" })
  end

  return nil
end

local function back()
  state.tool, state.form, state.cookiesOf, state.rule, state.proxyForm = nil, nil, nil, nil, nil
  draw()
end

local function top(session: sessions.Session): UiNode
  local name = inner(session)

  if name then
    return header.page(name, back, buttons(session))
  end

  local details: { [views.Page]: string } = { capture = text.capture(session) }

  return header.home(
    noctalia.tr("title"),
    details[state.page] or noctalia.tr(`pages.{state.page}_detail`),
    WIDTH,
    buttons(session)
  )
end

function draw()
  if not isOpen then
    return
  end

  local session = client.session()
  local height = screen.room(style.uiScale()).height - tokens.CONTROL.sm - style.GAP.block - 2 * tokens.PANEL_PADDING
  local problem = session.problem
  local width = WIDTH - sidebar.width() - style.GAP.block

  local view: views.View = {
    session = session,
    flows = client.flows(),
    state = state,
    width = width,
    height = height,
    send = client.send,
    update = update,
    show = show,
    openTool = openTool,
  }
  local side = sidebar.draw(view)
  local content: { UiNode } = {}

  if problem then
    view.height = height - style.text(NOTICE) - style.GAP.block
    content[1] = notice.draw(view, problem)
    content[1].props.height = style.text(NOTICE)
  end

  table.insert(content, page(view))

  panel.render(ui.column({ key = "panel", gap = style.GAP.block, align = "stretch" }, {
    top(session),
    ui.row({ key = "body", height = height, gap = style.GAP.block, align = "start" }, {
      side,
      ui.column({ key = "page", width = width, gap = style.GAP.block, align = "start" }, content),
    }),
  }))
end

local PAGES: { [string]: views.Page? } = {
  capture = "capture",
  browsers = "browsers",
  requests = "requests",
  host = "host",
  converter = "converter",
  proxies = "proxies",
  computer = "computer",
  containers = "containers",
  tools = "tools",
}

-- With the name of a page: `noctalia msg panel-open 8-six/devtools:panel browsers`.
function onOpen(context: string?)
  isOpen = true
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  lit.clear()
  states.forget()
  book.load(state)
  live.load(state)
  states.readRules(state)
  converter.load(state)
  proxies.load(state)
  show(PAGES[context or ""] or state.page)
  states.follow(state, draw)
end

local function leave()
  if isOpen then
    book.keep(state)
    live.leave(state)
  end

  converter.leave(state)
  isOpen = false
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onClose()
  leave()
end

function onExit()
  leave()
end

function onConfigChanged()
  style.follow()
  draw()
end

-- What the arrow of a page does.
function onKey(_chord: string, isPressed: boolean)
  if isPressed and inner(client.session()) then
    back()
  end
end

lit.start(draw)
mirror.watch(keys.SESSION, function()
  if isOpen then
    states.follow(state, draw)
    states.readCookies(state)
    draw()
  end
end)
mirror.watch(keys.FLOWS, draw)
