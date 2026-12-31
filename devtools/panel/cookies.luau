--!strict
-- The cookies of a profile, as they passed through the capture, by host.

local command = require("../shared/command.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local rows = require("../ui/rows.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local NAME = 110
local MOST = 240 -- rows, since the host draws 256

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

local function heading(cookies: { views.Cookie }, width: number): rows.Item
  local pairs: { string } = {}

  for i, cookie in cookies do
    pairs[i] = `{cookie.name}={cookie.value}`
  end

  local header = table.concat(pairs, "; ")

  return rows.item(`host:{cookies[1].host}`, style.CONTROL.sm + style.SPACE.sm, {
    label.value(cookies[1].host, { key = "host", fontWeight = "semibold", maxWidth = width / 2 }),
    kit.space(),
    copy("header", noctalia.tr("cookies.header"), `cookie: {header}`),
    copy("curl", "cURL", `-b {command.quote(header)}`),
  }, false)
end

function M.draw(view: views.View): { views.Part }
  local cookies, width = view.state.cookies, view.width

  if #cookies == 0 then
    return { { key = "cookies", children = { kit.note("none", noctalia.tr("cookies.empty"), width) } } }
  end

  local columns = rows.fit({ { width = NAME }, { width = 0, isMono = true, isQuiet = true } }, width)
  local items: { rows.Item } = {}
  local first = 1

  for i, cookie in cookies do
    if i == #cookies or cookies[i + 1].host ~= cookie.host then
      table.insert(items, heading(table.move(cookies, first, i, 1, {}), width))

      for j = first, i do
        local own = cookies[j]
        table.insert(
          items,
          rows.row(`{own.host}:{own.name}`, columns, { { words = own.name }, { words = own.value } }, false)
        )
      end

      first = i + 1
    end
  end

  if #items > MOST then
    table.move(items, #items + 1, #items + #items - MOST, MOST + 1)
    table.insert(items, rows.words("more", noctalia.tr("cookies.more", { count = #cookies }), width))
  end

  return { { key = "cookies", children = { rows.list("list", width, view.height, items) } } }
end

return table.freeze(M)
