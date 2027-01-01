--!strict
-- The page with what the servers said to the keys.

local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")
local form = require("../ui/form.luau")
local header = require("../shared/header.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local GITHUB, GITHUB_KEYS = "github.com", "https://github.com/settings/keys"
local LOOKS: { [string]: blocks.Look? } = {
  ok = { glyph = "circle-check", color = style.GOOD },
  waiting = { glyph = "clock", color = rows.QUIET },
  running = { glyph = "fingerprint", color = "primary" }, -- 1Password asks now
}
local BAD: blocks.Look = { glyph = "alert-circle", color = "error" }

local M = {}

local function isBusy(tests: { client.Test }): boolean
  for _, test in tests do
    if test.state == "waiting" or test.state == "running" then
      return true
    end
  end

  return false
end

local function row(view: views.View, test: client.Test, twin: client.Test?): blocks.Row
  local shown = view.state.book
  local one: any = book.find(if test.kind == "account" then shown.accounts else shown.servers, test.id)
  local isBad = LOOKS[test.state] == nil or twin ~= nil
  local said = if twin then noctalia.tr("test.twin") else noctalia.tr(`test.{test.state}`)
  local isServer = test.kind == "server"
  local place = if isServer and one then text.keyName(shown, one.key) else test.host

  return {
    key = test.key,
    look = if isBad then BAD else LOOKS[test.state] :: any,
    title = if one and not isServer then one.name else test.host,
    detail = if isBad then said else place,
    value = if isBad then test.login else test.login or said,
    valueColor = if isBad then "error" else nil,
    tooltip = if isBad then place else nil,
  }
end

-- What helps with this answer, or nil.
local function help(view: views.View, test: client.Test, twin: client.Test?): UiNode?
  local handlers, shown = view.handlers, view.state.book
  local actions: { UiNode } = {}

  if test.state == "host" then
    table.insert(
      actions,
      form.side("trust", "terminal-2", noctalia.tr("button.trust"), function()
        handlers.send("trust", test.key)
      end)
    )
  elseif test.state == "agent" then
    table.insert(
      actions,
      form.side("app", "lock-open", noctalia.tr("button.app"), function()
        handlers.send("open_app")
      end)
    )
  elseif test.state == "denied" or twin then
    local one: any = book.find(if test.kind == "account" then shown.accounts else shown.servers, test.id)
    local key = if one then book.keyOf(shown, one.key) else nil
    local id = `test:{test.key}`
    local isCopied = view.copied == id

    if key then
      table.insert(
        actions,
        form.side(
          "copy",
          if isCopied then "check" else "copy",
          noctalia.tr(if isCopied then "key.copied" else "key.copy"),
          function()
            handlers.copy(id, `{key.kind} {key.blob} {key.name}`)
          end
        )
      )
    end

    if test.host == GITHUB then
      table.insert(
        actions,
        form.side("site", "external-link", noctalia.tr("button.github"), function()
          handlers.open(GITHUB_KEYS)
        end)
      )
    end
  end

  return if #actions > 0
    then ui.row({ key = `help:{test.key}`, width = view.inside, gap = style.GAP.icon }, actions)
    else nil
end

local function group(view: views.View, kind: string, title: string): UiNode?
  local nodes: { UiNode } = {}

  for _, test in view.state.tests do
    if test.kind == kind then
      local twin = client.twin(view.state, test)
      table.insert(nodes, blocks.row("tests", row(view, test, twin), view.inside))
      table.insert(nodes, help(view, test, twin) :: any)
    end
  end

  return if #nodes > 0
    then form.card(`tests:{kind}`, title, nil, nil, {
      ui.column({ key = "rows", width = view.inside, gap = style.GAP.mark, align = "start" }, nodes),
    })
    else nil
end

function M.draw(view: views.View): { UiNode }
  local again = header.button("again", "refresh", noctalia.tr("button.test_all"), function()
    view.handlers.test()
  end, not isBusy(view.state.tests))
  local children: { UiNode } = { header.page(noctalia.tr("test.title"), view.handlers.back, { again }) }
  table.insert(children, group(view, "account", noctalia.tr("accounts.title")) :: any)
  table.insert(children, group(view, "server", noctalia.tr("servers.title")) :: any)

  if #view.state.tests == 0 then
    table.insert(
      children,
      blocks.stage({
        key = "none",
        width = view.width,
        look = { glyph = "plug-connected", color = rows.QUIET },
        title = noctalia.tr("test.none"),
        detail = noctalia.tr("test.none_detail"),
      }, nil, {})
    )
  end

  return children
end

return table.freeze(M)
