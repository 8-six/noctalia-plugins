--!strict
-- What the traffic and the HTTP client do with a request, beyond showing it.

local book = require("./book.luau")
local client = require("../lib/client.luau")
local detail = require("./detail.luau")
local files = require("../lib/files.luau")
local http = require("./client.luau")
local keys = require("../lib/keys.luau")
local needs = require("../lib/needs.luau")
local rules = require("../lib/rules.luau")
local rulesPart = require("./rules.luau")
local sessions = require("../lib/session.luau")
local storage = require("../shared/storage.luau")
local views = require("./view.luau")

type Handed = { request: any, trims: boolean }

local M = {}

local function newestChrome(session: sessions.Session): string?
  for _, target in session.targets do
    if string.find(target, "^chrome%d+$") then
      return target
    end
  end

  return nil
end

-- The HTTP client has a window of its own, which takes the request from a file.
local function hand(shown: views.Detail, target: string?, trims: boolean, openWindow: (views.Page) -> ())
  local request = detail.request(shown)
  request.target = target or ""
  storage.write(files.HANDED, { request = request, trims = trims } :: Handed)
  noctalia.state.set(keys.HANDED, noctalia.nowMs())
  openWindow("client")
end

-- In the HTTP client: what was handed over.
function M.take(state: views.State)
  local handed = storage.read(files.HANDED)

  if type(handed) ~= "table" or type(handed.request) ~= "table" then
    return
  end

  state.wire = "http"
  book.open(state, handed.request)

  if handed.trims then
    book.trim(state)
  end
end

function M.ofRules(state: views.State, draw: () -> ()): rulesPart.Actions
  local function keep()
    storage.write(files.RULES, state.rules)
    client.send("rules")
    draw()
  end

  return {
    edit = function(rule)
      state.section, state.rule, state.ruleMistake = "rules", table.clone(rule), nil
      draw()
    end,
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
        keep()
      end
    end,
    keep = keep,
  }
end

function M.ofTraffic(
  state: views.State,
  ruleActions: rulesPart.Actions,
  draw: () -> (),
  openWindow: (views.Page) -> ()
): detail.Actions
  return {
    chrome = newestChrome(client.session()),
    open = function(shown, target)
      hand(shown, target, false, openWindow)
    end,
    trim = function(shown)
      hand(shown, nil, true, openWindow)
    end,
    compare = function(number)
      state.section, state.left, state.right, state.picking = "compare", number, nil, nil
      draw()
    end,
    rule = function(shown)
      ruleActions.edit(rules.new("block", (string.match(shown.url, "^%a+://([^?#]+)") or shown.url)))
    end,
  }
end

function M.ofClient(state: views.State, draw: () -> ()): http.Actions
  return {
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
end

return table.freeze(M)
