--!strict
-- What a request goes out with, to choose from lists: the browser to look like, whose cookies, and the proxy.

local browsers = require("../lib/browsers.luau")
local kit = require("../ui/kit.luau")
local picker = require("./picker.luau")
local requests = require("../lib/requests.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local WIDTH = 132
local LEAST_WIDTH = 96

local M = {}

-- The first name stands for none.
local function pick(
  view: views.View,
  key: string,
  names: { string },
  ids: { string },
  chosen: string,
  onPick: (string) -> ()
): picker.Pick
  return {
    key = key,
    width = style.text(WIDTH),
    names = names,
    ids = ids,
    chosen = chosen,
    onPick = function(id)
      view.update(function()
        onPick(id)
      end)
    end,
  }
end

local function target(view: views.View, draft: requests.Request): picker.Pick
  local ids, names = { "" }, { noctalia.tr("client.as_curl") }

  for _, name in view.session.targets do
    local browser, version = string.match(name, "^(%l+)(%d+)$")
    table.insert(ids, name)
    table.insert(names, `{string.upper(string.sub(browser or name, 1, 1))}{string.sub(browser or name, 2)} {version}`)
  end

  return pick(view, "target", names, ids, draft.target, function(id)
    draft.target = id
  end)
end

local function session(view: views.View, draft: requests.Request): picker.Pick
  local ids, names = { "" }, { noctalia.tr("client.no_session") }

  for _, profile in view.session.profiles do
    table.insert(ids, profile.id)
    table.insert(names, noctalia.tr("client.session", { name = profile.name }))
  end

  return pick(view, "session", names, ids, draft.session, function(id)
    draft.session = id
  end)
end

local function proxy(view: views.View, draft: requests.Request): picker.Pick
  local ids, names = { "" }, { noctalia.tr("client.no_proxy") }

  for _, saved in view.state.proxies do
    table.insert(ids, saved.address)
    table.insert(names, saved.name)
  end

  -- One that came with an imported request.
  if not table.find(ids, draft.proxy) then
    table.insert(ids, draft.proxy)
    table.insert(names, browsers.proxyName(draft.proxy))
  end

  return pick(view, "proxy", names, ids, draft.proxy, function(address)
    draft.proxy = address
  end)
end

-- The buttons for a row, and the choices of the open one for the line under it,
-- with how high they are. All of the buttons take `width` at most. WebSocket cannot look like a browser.
function M.draw(
  view: views.View,
  draft: requests.Request,
  width: number,
  hasTarget: boolean
): ({ UiNode }, UiNode?, number)
  local picks: { picker.Pick } = { session(view, draft), proxy(view, draft) }
  local buttons: { UiNode } = {}
  local open: UiNode?, height = nil, 0

  if hasTarget and sessions.has(view.session, "curl-impersonate") then
    table.insert(picks, 1, target(view, draft))
  elseif hasTarget then
    buttons[1] = kit.button({
      key = "target",
      text = noctalia.tr("client.as_browser"),
      tooltip = noctalia.tr("tools.curl-impersonate.without"),
      onClick = function()
        view.openTool("curl-impersonate")
      end,
    })
  end

  for _, own in picks do
    own.width = math.min(own.width, math.max(LEAST_WIDTH, (width - #picks * style.SPACE.sm) / #picks))
    table.insert(buttons, picker.draw(view, own))

    if view.state.choosing == own.key then
      open, height = picker.choices(view, own), picker.height(own) + 2 * style.SPACE.xs
    end
  end

  return buttons, open, height
end

return table.freeze(M)
