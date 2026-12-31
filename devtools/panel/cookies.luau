--!strict
-- The cookies of a profile, as they passed through the capture, by host.

local command = require("../shared/command.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local style = require("../ui/style.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local NAME = 0.35 -- of the width

local M = {}

-- From the file of the addon: values by name, by host.
function M.read(value: any): { views.Cookie }
  local list: { views.Cookie } = {}

  for host, jar in if type(value) == "table" then value :: { [any]: any } else {} do
    for name, content in if type(jar) == "table" then jar :: { [any]: any } else {} do
      table.insert(list, { host = tostring(host), name = tostring(name), value = tostring(content) })
    end
  end

  table.sort(list, function(a: views.Cookie, b: views.Cookie)
    return if a.host == b.host then a.name < b.name else a.host < b.host
  end)

  return list
end

local function copy(key: string, words: string, content: string): UiNode
  return kit.button({
    key = key,
    text = words,
    onClick = function()
      noctalia.copyToClipboard(content, "text/plain")
    end,
  })
end

local function host(cookies: { views.Cookie }, width: number): UiNode
  local room = style.inside(width)
  local pairs: { string } = {}
  local rows: { UiNode } = {}

  for i, cookie in cookies do
    pairs[i] = `{cookie.name}={cookie.value}`
    rows[i] = ui.row({ key = cookie.name, gap = style.GAP.block, align = "center" }, {
      label.cell(
        room * NAME,
        "start",
        label.value(cookie.name, { fontFamily = style.FONT, fontSize = style.TYPE.dense })
      ),
      label.quiet(
        cookie.value,
        { key = "value", fontFamily = style.FONT, maxWidth = room * (1 - NAME) - style.GAP.block }
      ),
    })
  end

  local header = table.concat(pairs, "; ")
  return style.card(cookies[1].host, {
    title.draw(cookies[1].host, {
      copy("header", noctalia.tr("cookies.header"), `cookie: {header}`),
      copy("curl", "cURL", `-b {command.quote(header)}`),
    }, room * 0.6),
    ui.column({ key = "rows", gap = style.SPACE.xs, align = "start" }, rows),
  })
end

function M.draw(view: views.View): UiNode
  local cookies = view.state.cookies

  if #cookies == 0 then
    return kit.empty("cookie", noctalia.tr("cookies.empty"), noctalia.tr("cookies.detail"), view.width, view.height)
  end

  local width = kit.scrolled(view.width)
  local children: { UiNode } = {}
  local first = 1

  for i, cookie in cookies do
    if i == #cookies or cookies[i + 1].host ~= cookie.host then
      table.insert(children, host(table.move(cookies, first, i, 1, {}), width))
      first = i + 1
    end
  end

  return kit.scroll("cookies", view.width, view.height, style.GAP.block, children)
end

return table.freeze(M)
