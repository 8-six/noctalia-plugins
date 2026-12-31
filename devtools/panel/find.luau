--!strict
-- Where something that a page shows comes from: the answers that have it, and the way to it inside of each.

local client = require("../lib/client.luau")
local detail = require("./detail.luau")
local files = require("../lib/files.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local pretty = require("../lib/pretty.luau")
local rows = require("../ui/rows.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local LIST_SHARE = 0.4
local ROW, KIND = 42, 76
local PLACE, NAME = 34, 72 -- how high the way is, and how wide the names of the facts are
local CLOSED = '^"([{%[].*[}%]])"(,?)$' -- how the addon writes what it left out

local M = {}

local function around(value: any): { pretty.Line }
  local lines = pretty.lines(tostring(value.around or ""))
  local position = tonumber(value.position)

  for i, line in lines do
    local closed, comma = string.match(line.text, CLOSED)

    if closed and comma and string.find(closed, "…", 1, true) then
      line.text, line.kind = closed .. comma, "mark"
    end

    line.isLit = position ~= nil and i == position + 2 -- the first line is the bracket
  end

  return lines
end

-- What the addon wrote. nil when the file is of something else.
function M.read(value: any): views.Found?
  if type(value) ~= "table" or type(value.found) ~= "table" then
    return nil
  end

  local tried: { string } = {}
  local places: { views.Place } = {}

  for i, form in if type(value.tried) == "table" then value.tried :: { any } else {} do
    tried[i] = tostring(form)
  end

  for i, one in value.found :: { any } do
    places[i] = {
      number = tostring(one.number),
      method = tostring(one.method),
      host = tostring(one.host),
      path = tostring(one.path),
      kind = tostring(one.kind),
      place = tostring(one.place),
      value = tostring(one.value),
      around = around(one),
      page = tostring(one.page or ""),
      asker = tostring(one.asker or ""),
      cookies = tonumber(one.cookies) or 0,
    }
  end

  return { tried = tried, places = places }
end

local function look(view: views.View)
  local typed = noctalia.string.trim(view.state.wanted)

  if typed == "" then
    return
  end

  view.update(function(state)
    state.wanted, state.place = typed, 1
  end)
  -- In a file, since what people look for may be private.
  storage.write(files.WANTED, { text = typed })
  client.send("find")
end

local function bar(view: views.View): { UiNode }
  local found = view.session.found
  local isLooking = found ~= nil and found.isLooking
  local result = view.state.found
  local children: { UiNode } = {
    kit.row("search", {
      ui.input({
        key = "wanted",
        value = view.state.wanted,
        placeholder = noctalia.tr("find.example"),
        controlSize = "sm",
        flexGrow = 1,
        onChange = function(typed)
          view.state.wanted = typed
        end,
        onSubmit = function()
          look(view)
        end,
      }),
      kit.button({
        key = "find",
        text = noctalia.tr(if isLooking then "find.looking" else "find.find"),
        variant = "primary",
        isEnabled = not isLooking and view.session.capture.state == "on",
        onClick = function()
          look(view)
        end,
      }),
    }),
  }

  if result and #result.tried > 0 then
    local words = noctalia.tr("find.tried", { forms = table.concat(result.tried, ", ") })
    table.insert(children, label.quiet(words, { key = "tried", maxWidth = view.width }))
  end

  if result and #result.places == 0 then
    table.insert(children, kit.note("none", noctalia.tr("find.none"), view.width))
  end

  return children
end

local function choose(view: views.View, position: number, place: views.Place)
  view.update(function(state)
    state.place, state.number, state.isCopying = position, place.number, false
  end)
  view.send("detail", place.number)
end

local function sharesHost(places: { views.Place }): boolean
  for _, place in places do
    if place.host ~= places[1].host then
      return false
    end
  end

  return true
end

local function item(view: views.View, place: views.Place, position: number, width: number, isShort: boolean): rows.Item
  local kind = noctalia.tr(`find.kind.{place.kind}`)
  local room = width - style.text(KIND) - style.SPACE.sm

  return rows.item(
    `place{place.number}`,
    style.text(ROW),
    {
      ui.column({ key = "words", width = room, align = "start" }, {
        label.value(`{place.method} {if isShort then "" else place.host}{place.path}`, {
          key = "address",
          fontFamily = style.FONT,
          fontSize = style.TYPE.dense,
          maxWidth = room,
        }),
        label.quiet(`{place.place} = {place.value}`, { key = "place", fontFamily = style.FONT, maxWidth = room }),
      }),
      label.cell(style.text(KIND), "end", label.quiet(kind)),
    },
    view.state.place == position,
    function()
      choose(view, position, place)
    end
  )
end

local ASKERS: { [string]: string? } =
  { empty = "script", document = "document", script = "file", style = "file", image = "file", iframe = "document" }

local function askerOf(place: views.Place): string
  local asker = noctalia.tr(`find.asker.{ASKERS[place.asker] or "unknown"}`)

  return if place.cookies > 0 then `{asker}, {noctalia.trp("find.cookies", place.cookies)}` else asker
end

local function one(view: views.View, place: views.Place, height: number, actions: detail.Actions): views.Part
  local shown = view.state.detail
  local isRead = shown ~= nil and shown.number == place.number
  local width = view.width
  local facts: { kit.Fact } = { { name = noctalia.tr("find.type"), value = askerOf(place) } }

  if place.page ~= "" then
    table.insert(facts, 1, { name = noctalia.tr("find.page"), value = place.page })
  end

  local buttons = {
    kit.button({
      key = "see",
      text = noctalia.tr("find.see"),
      onClick = function()
        view.update(function(state)
          state.section, state.typed, state.group = "requests", "", "all"
        end)
      end,
    }),
  }
  local tools = detail.tools(if isRead then shown else nil, actions)
  local taken = style.text(PLACE) + kit.factsHeight(#facts) + 2 * style.CONTROL.sm + 4 * style.SPACE.sm

  return {
    key = "place",
    children = {
      kit.title(noctalia.tr(`find.way.{place.kind}`), width, nil, {
        kit.button({
          key = "copy",
          text = noctalia.tr("detail.copy"),
          onClick = function()
            noctalia.copyToClipboard(place.place, "text/plain")
          end,
        }),
      }),
      label.value(place.place, {
        key = "way",
        fontFamily = style.FONT,
        fontSize = style.TYPE.dense,
        maxWidth = width,
        maxLines = 2,
      }),
      kit.code(`around{place.number}`, place.around, width, math.max(style.CONTROL.lg, height - taken)),
      kit.facts("who", width, NAME, facts),
      kit.row("actions", table.move(tools, 1, #tools, 2, buttons)),
    },
    gap = style.SPACE.sm,
  }
end

function M.draw(view: views.View, height: number, actions: detail.Actions): { views.Part }
  local found = view.state.found
  local top = bar(view)
  local parts: { views.Part } = { { key = "find", children = top, gap = style.SPACE.sm } }

  if found == nil or #found.places == 0 then
    return parts
  end

  local isShort = sharesHost(found.places)
  local items: { rows.Item } = {}

  for i, place in found.places do
    items[i] = item(view, place, i, view.width - tokens.SCROLL_GUTTER, isShort)
  end

  local room = height - style.CONTROL.sm - (#top - 1) * style.text(ROW) / 2 - view.between
  local list = math.min(rows.heightOf(items), room * LIST_SHARE // 1)
  table.insert(top, rows.list("places", view.width, list, items))
  table.insert(parts, one(view, found.places[view.state.place] or found.places[1], room - list, actions))

  return parts
end

return table.freeze(M)
