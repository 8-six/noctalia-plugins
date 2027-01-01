--!strict
-- [[panel]] The accounts as a wallet of cards, and a page for each thing to do with them.

local accountPage = require("./panel/account.luau")
local addressPage = require("./panel/address.luau")
local book = require("./lib/book.luau")
local choices = require("./panel/choices.luau")
local client = require("./lib/client.luau")
local clock = require("./shared/clock.luau")
local header = require("./shared/header.luau")
local keys = require("./lib/keys.luau")
local lit = require("./shared/lit.luau")
local measure = require("./shared/measure.luau")
local mirror = require("./shared/mirror.luau")
local motion = require("./shared/motion.luau")
local notice = require("./panel/notice.luau")
local recent = require("./panel/recent.luau")
local screen = require("./shared/screen.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local tokens = require("./shared/tokens.luau")
local views = require("./panel/view.luau")
local wallet = require("./panel/wallet.luau")

local WIDTH = 420 - 2 * tokens.PANEL_PADDING -- of the manifest
local LEAVES = 96 + 2 * tokens.PANEL_PADDING -- of the screen, for the bar and the margins
local COPIED_MS = 1500
local OPEN_TURN = 180 -- of an arrow that points down

local isOpen, isPlaced = false, false
local animator = motion.new()
local pages: { views.Page } = {} -- the last one is shown, and back goes to the one before
local serial = 0
local view: views.View

local draw: () -> ()

local function fileUrl(path: string): string
  local escaped = string.gsub(path, "[^%w/%._~%-]", function(letter)
    return string.format("%%%02X", string.byte(letter))
  end)

  return `file://{escaped}`
end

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
  addAddress = function(words, target)
    view.query, view.scope = words, nil
    view.queryKey, view.target = tostring(newSerial()), target
    push("address")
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
  -- xdg-open cannot point at a file, so the file manager is asked first.
  reveal = function(path)
    local full = noctalia.expandPath(path)
    local folder = string.match(full, "^(.*)/[^/]*$") or "/"

    noctalia.runAsync({
      "gdbus",
      "call",
      "--session",
      "--dest=org.freedesktop.FileManager1",
      "--object-path=/org/freedesktop/FileManager1",
      "--method=org.freedesktop.FileManager1.ShowItems",
      string.format("['%s']", fileUrl(full)),
      "''",
    }, function(result)
      if result.exitCode ~= 0 then
        noctalia.runAsync({ "xdg-open", folder })
      end
    end)
  end,
  filter = function(who)
    view.who = who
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
        hidesPhoto = false,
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
}

local function home(): UiNode
  local state = view.state
  local buttons: { UiNode } = {}

  local function add(key: string, glyph: string, onClick: () -> ())
    table.insert(buttons, header.button(key, glyph, noctalia.tr(`header.{key}`), onClick))
  end

  if #state.book.accounts > 0 then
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

  if page == "address" then
    return addressPage.draw(view)
  elseif page == "recent" then
    return recent.draw(view)
  elseif page == "choices" then
    return choices.draw(view)
  elseif page == "account" and view.account then
    return accountPage.draw(view, view.account)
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
      opened = use.id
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
    panel.setNeedsFrameTick(motion.isActive(animator))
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
    turn = function(id, isOpened)
      return motion.value(animator, id, if isOpened then OPEN_TURN else 0, motion.SPATIAL)
    end,
    handlers = handlers,
  }
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  lit.clear()
  motion.forget(animator, "")
  motion.readShell(animator)
  draw()
end

function onClose()
  isOpen = false
  panel.setNeedsFrameTick(false)
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onExit()
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onConfigChanged()
  style.follow()
  draw()
end

function onFrameTick(deltaMs: string)
  if motion.tick(animator, tonumber(deltaMs) or 0) then
    draw()
  end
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
