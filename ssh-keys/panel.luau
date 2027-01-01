--!strict
-- [[panel]] The accounts as a wallet of cards, and a page for each thing to do with them.

local accountPage = require("./panel/account.luau")
local book = require("./lib/book.luau")
local choices = require("./panel/choices.luau")
local client = require("./lib/client.luau")
local clock = require("./shared/clock.luau")
local find = require("./panel/find.luau")
local header = require("./shared/header.luau")
local keys = require("./lib/keys.luau")
local lit = require("./shared/lit.luau")
local measure = require("./ui/measure.luau")
local mirror = require("./shared/mirror.luau")
local notice = require("./panel/notice.luau")
local recent = require("./panel/recent.luau")
local screen = require("./shared/screen.luau")
local serverPage = require("./panel/server.luau")
local style = require("./ui/style.luau")
local tests = require("./panel/tests.luau")
local text = require("./ui/text.luau")
local tokens = require("./shared/tokens.luau")
local views = require("./panel/view.luau")
local wallet = require("./panel/wallet.luau")

local WIDTH = 420 - 2 * tokens.PANEL_PADDING -- of the manifest
local LEAVES = 96 + 2 * tokens.PANEL_PADDING -- of the screen, for the bar and the margins
local COPIED_MS = 1500

local isOpen, isPlaced = false, false
local pages: { views.Page } = {} -- the last one is shown, and back goes to the one before
local serial = 0
local view: views.View

local draw: () -> ()

local function newSerial(): number
  serial += 1
  return serial
end

local function push(page: views.Page)
  -- A page that is there already is gone back to.
  local known = table.find(pages, page)

  if known then
    table.move(pages, #pages + 1, 2 * #pages - known, known + 1)
  else
    table.insert(pages, page)
  end
end

local handlers: views.Handlers = {
  send = client.send,
  draw = function()
    draw()
  end,
  toggle = function(id)
    view.opened = if view.opened == id and #pages == 0 then nil else id
    draw()
  end,
  show = function(page)
    push(page)
    draw()
  end,
  back = function()
    table.remove(pages)
    draw()
  end,
  type = function(words)
    view.query, view.scope = words, nil
    draw()
  end,
  search = function(words, target)
    view.query, view.scope = words, nil
    view.queryKey, view.target = tostring(newSerial()), target
    push("find")
    draw()
  end,
  copy = function(key, words)
    if noctalia.copyToClipboard(words, "text/plain;charset=utf-8") then
      view.copied = key
      draw()

      clock.after(COPIED_MS, function()
        view.copied = nil
        draw()
      end)
    end
  end,
  open = function(url)
    noctalia.runAsync({ "xdg-open", url })
  end,
  filter = function(who)
    view.who = who
    draw()
  end,
  test = function(kind, id)
    client.send("test", { kind = kind, id = id })
    push("tests")
    draw()
  end,
  editAccount = function(id, place)
    local state = view.state
    local known: book.Account? = book.find(state.book.accounts, id)
    local colors = book.COLORS
    local account: book.Account = if known
      then table.clone(known)
      else {
        id = "",
        name = "",
        author = state.author,
        mail = state.mail,
        key = "",
        signs = book.SAME,
        places = {},
        color = colors[#state.book.accounts % #colors + 1],
        glyph = "",
        letters = "",
      }
    account.places = table.clone(account.places)
    table.insert(account.places, place :: any)
    view.account = {
      serial = newSerial(),
      account = account,
      isNew = known == nil,
      place = "",
      placeProblem = false,
      cleared = 0,
      isChecked = false,
      isLeaving = false,
    }
    push("account")
    draw()
  end,
  editServer = function(id, host)
    local known: book.Server? = book.find(view.state.book.servers, id)
    local server: book.Server = if known
      then table.clone(known)
      else { id = "", hosts = {}, user = "", key = "", jump = "", forwards = false }
    view.server = {
      serial = newSerial(),
      server = server,
      isNew = known == nil,
      hosts = host or table.concat(server.hosts, ", "),
      port = tostring(server.port or ""),
      isChecked = false,
      isLeaving = false,
    }
    push("server")
    draw()
  end,
}

local function home(): UiNode
  local state = view.state
  local hasAny = #state.book.accounts + #state.book.servers > 0
  local buttons: { UiNode } = {}

  local function add(key: string, glyph: string, onClick: () -> ())
    table.insert(buttons, header.button(key, glyph, noctalia.tr(`header.{key}`), onClick))
  end

  if hasAny then
    if style.config().hasHistoryButton then
      add("history", style.glyph("history", "history"), function()
        handlers.show("recent")
      end)
    end

    add("find", "search", function()
      handlers.search("")
    end)
    add("test", "plug-connected", function()
      handlers.test()
    end)
    add("account", "plus", function()
      handlers.editAccount()
    end)
  end

  add("choices", "settings", function()
    handlers.show("choices")
  end)

  local detail = if state.book.choices.isOn then "1Password" else noctalia.tr("off")

  return header.home(noctalia.tr("title"), if text.trouble(state) then "" else detail, WIDTH, buttons)
end

local function content(): { UiNode }
  local page = pages[#pages]

  if page == "find" then
    return find.draw(view)
  elseif page == "recent" then
    return recent.draw(view)
  elseif page == "tests" then
    return tests.draw(view)
  elseif page == "choices" then
    return choices.draw(view)
  elseif page == "account" and view.account then
    return accountPage.draw(view, view.account)
  elseif page == "server" and view.server then
    return serverPage.draw(view, view.server)
  end

  local children = wallet.draw(view)
  table.insert(children, 1, home())
  local warning = notice.of(view)

  if warning then
    table.insert(children, 2, warning)
  end

  return children
end

-- What is higher than the screen scrolls, between its header and the button that ends it.
local function fitted(): UiNode
  view.width, view.inside = WIDTH, style.inside(WIDTH)
  local children = content()
  local node = ui.column({ key = "panel", gap = style.GAP.block, align = "stretch" }, children)
  local most = screen.size(style.uiScale()).height - LEAVES

  if measure.height(node) <= most then
    return node
  end

  view.width = WIDTH - tokens.SCROLL_GUTTER
  view.inside = style.inside(view.width)
  children = content()
  local top = table.remove(children, 1) :: UiNode
  local last = if children[#children].props.key == "save" then table.remove(children) else nil
  local inset = tokens.SCROLL_INSET.x -- the scroll keeps it at its sides, so it starts further left
  local all: { UiNode } = {
    top,
    ui.column({
      key = `scroll:{pages[#pages] or "wallet"}`,
      width = WIDTH + 2 * inset,
      flexGrow = 1,
      align = "stretch",
      translateX = -inset,
    }, { ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.block, align = "stretch" }, children) }),
  }
  table.insert(all, last :: any)

  return ui.column({ key = "panel", height = most, gap = style.GAP.block, align = "stretch" }, all)
end

-- The card that is open at first, once the accounts are known.
local function place(state: client.State)
  local first = state.book.accounts[1]
  local wanted = style.config().openCard
  local opened: string? = if first then first.id else nil

  for _, use in if wanted == "last" then state.uses else {} do
    if use.kind ~= "none" then
      opened = if use.kind == "server" then views.SERVERS else use.id
      break
    end
  end

  view.opened = if wanted == "none" then nil else opened
  isPlaced = true
end

function draw()
  local state = client.state()

  if isOpen and state then
    view.state = state

    if not isPlaced then
      place(state)
    end

    panel.render(fitted())
  end
end

function onOpen()
  isOpen, isPlaced, pages = true, false, {}
  view = {
    state = client.state() :: any,
    width = WIDTH,
    inside = style.inside(WIDTH),
    query = "",
    queryKey = tostring(newSerial()),
    who = views.ALL,
    handlers = handlers,
  }
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  lit.clear()
  draw()
end

function onClose()
  isOpen = false
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onExit()
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onConfigChanged()
  style.follow()
  draw()
end

function update()
  clock.tick()
end

-- What the arrow of a page does.
function onKey(_chord: string, isPressed: boolean)
  if isPressed and #pages > 0 then
    handlers.back()
  end
end

lit.start(draw)
mirror.watch(keys.STATE, draw)
