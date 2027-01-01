--!strict
-- What the sites said to the key of an account the last time, and what helps when it was no.

local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")
local form = require("../ui/form.luau")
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

local function row(test: client.Test, twin: client.Test?): blocks.Row
  local isBusy = test.state == "waiting" or test.state == "running"
  local isBad = LOOKS[test.state] == nil or twin ~= nil
  local age = text.age(test.at)
  local said = noctalia.tr(`test.{test.state}`)

  return {
    key = test.key,
    look = if isBad then BAD else LOOKS[test.state] :: any,
    title = `{test.host}{if test.login then ` · {test.login}` else ""}`,
    detail = if twin then noctalia.tr("test.twin") elseif isBad then said else nil,
    value = if isBusy then said else age,
  }
end

local function copy(view: views.View, test: client.Test): UiNode?
  local shown = view.state.book
  local one: book.Account? = book.find(shown.accounts, test.id)
  local key = if one then book.keyOf(shown, one.key) else nil
  local id = `test:{test.key}`
  local isCopied = view.copied == id

  if key == nil then
    return nil
  end

  return form.side(
    "copy",
    if isCopied then "check" else "copy",
    noctalia.tr(if isCopied then "key.copied" else "key.copy"),
    function()
      view.handlers.copy(id, `{key.kind} {key.blob} {key.name}`)
    end
  )
end

local function help(view: views.View, test: client.Test, twin: client.Test?): UiNode?
  local handlers = view.handlers
  local actions: { UiNode } = {}

  if test.state == "host" then
    table.insert(
      actions,
      form.side("trust", "terminal-2", noctalia.tr("button.trust"), function()
        handlers.send("trust", test.key)
      end)
    )
  elseif test.state == "denied" or twin then
    table.insert(actions, copy(view, test) :: any)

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

-- nil for an account that was never tested.
function M.draw(view: views.View, id: string): UiNode?
  local nodes: { UiNode } = {}

  for _, test in client.testsOf(view.state, id) do
    local twin = client.twin(view.state, test)
    table.insert(nodes, blocks.row("tests", row(test, twin), view.inside))
    table.insert(nodes, help(view, test, twin) :: any)
  end

  return if #nodes > 0
    then ui.column({ key = "tests", width = view.inside, gap = style.GAP.mark, align = "start" }, nodes)
    else nil
end

return table.freeze(M)
