--!strict
-- What a request goes out with, to choose from lists: the browser to look like, whose cookies, and the proxy.

local browsers = require("../lib/browsers.luau")
local kit = require("../ui/kit.luau")
local requests = require("../lib/requests.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

type Pick = { key: string, names: { string }, ids: { string }, chosen: string, onPick: (string) -> () }

local WIDTH, NARROW, NARROWEST = 150, 118, 104

local M = {}

local function hasProxies(view: views.View, draft: requests.Request): boolean
  return #view.state.proxies > 0 or draft.proxy ~= ""
end

-- Three of them and the buttons share a row of the HTTP client.
local function widthOf(view: views.View, draft: requests.Request): number
  if view.state.wire ~= "http" or not hasProxies(view, draft) then
    return WIDTH
  end

  return if style.isTextLarge() then NARROWEST else NARROW
end

-- The first name stands for none.
local function pick(view: views.View, draft: requests.Request, own: Pick): UiNode
  return ui.row({ key = own.key, width = widthOf(view, draft) }, {
    ui.select({
      key = "select",
      options = own.names,
      selectedIndex = (table.find(own.ids, own.chosen) or 1) - 1,
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(index)
        own.onPick(own.ids[(tonumber(index) or 0) + 1] or "")
      end,
    }),
  })
end

function M.target(view: views.View, draft: requests.Request): UiNode
  if not sessions.has(view.session, "curl-impersonate") then
    return kit.button({
      key = "target",
      glyph = "download",
      text = noctalia.tr("client.as_browser"),
      tooltip = noctalia.tr("tools.curl-impersonate.without"),
      onClick = function()
        view.openTool("curl-impersonate")
      end,
    })
  end

  local ids, names = { "" }, { noctalia.tr("client.as_curl") }

  for _, name in view.session.targets do
    table.insert(ids, name)
    local browser, version = string.match(name, "^(%l+)(%d+)$")
    table.insert(names, `{string.upper(string.sub(browser or name, 1, 1))}{string.sub(browser or name, 2)} {version}`)
  end

  return pick(view, draft, {
    key = "target",
    names = names,
    ids = ids,
    chosen = draft.target,
    onPick = function(id)
      draft.target = id
    end,
  })
end

function M.session(view: views.View, draft: requests.Request): UiNode
  local ids, names = { "" }, { noctalia.tr("client.no_session") }

  for _, profile in view.session.profiles do
    table.insert(ids, profile.id)
    table.insert(names, noctalia.tr("client.session", { name = profile.name }))
  end

  return pick(view, draft, {
    key = "session",
    names = names,
    ids = ids,
    chosen = draft.session,
    onPick = function(id)
      draft.session = id
    end,
  })
end

-- nil while none is saved.
function M.proxy(view: views.View, draft: requests.Request): UiNode?
  local ids, names = { "" }, { noctalia.tr("client.no_proxy") }

  if not hasProxies(view, draft) then
    return nil
  end

  for _, saved in view.state.proxies do
    table.insert(ids, saved.address)
    table.insert(names, saved.name)
  end

  -- One that came with an imported request.
  if not table.find(ids, draft.proxy) then
    table.insert(ids, draft.proxy)
    table.insert(names, browsers.proxyName(draft.proxy))
  end

  return pick(view, draft, {
    key = "proxy",
    names = names,
    ids = ids,
    chosen = draft.proxy,
    onPick = function(address)
      draft.proxy = address
    end,
  })
end

return table.freeze(M)
