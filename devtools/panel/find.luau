--!strict
-- Where something that a page shows comes from: the answers that have it, and the way to it inside of each.

local client = require("../lib/client.luau")
local detail = require("./detail.luau")
local files = require("../lib/files.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local pretty = require("../lib/pretty.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local LIST_SHARE = 0.46
local ROW, PADDING, RADIUS = 46, 8, 6
local PLACE, WHO = 34, 40 -- how high the way is, and who asked
local NAME = 0.24 -- of the width, for the names of the facts
local CLOSED = '^"([{%[].*[}%]])"(,?)$' -- how the addon writes what it left out
local CHOSEN = "primary/0.14"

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

local function bar(view: views.View): UiNode
  local found = view.session.found
  local isLooking = found ~= nil and found.isLooking
  local result = view.state.found
  local tried = if result and #result.tried > 0
    then noctalia.tr("find.tried", { forms = table.concat(result.tried, ", ") })
    else ""

  return kit.row("search", {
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
      glyph = "search",
      text = noctalia.tr(if isLooking then "find.looking" else "find.find"),
      variant = "primary",
      isEnabled = not isLooking and view.session.capture.state == "on",
      onClick = function()
        look(view)
      end,
    }),
    label.quiet(tried, { key = "tried", maxWidth = view.width * 0.34 }),
  })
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

local function row(view: views.View, place: views.Place, position: number, width: number, isShort: boolean): UiNode
  local room = width - 2 * PADDING
  local isFirst = position == 1 and place.kind == "json"
  local share = if style.isTextLarge() then 0.54 else 0.64
  local kind = noctalia.tr(if isFirst then "find.simplest" else `find.kind.{place.kind}`)
  local id = `place{place.number}`

  return lit.on(
    id,
    ui.column({
      key = id,
      height = style.text(ROW),
      paddingH = PADDING,
      gap = style.GAP.mark,
      justify = "center",
      align = "stretch",
      radius = style.softened(RADIUS),
      fill = if view.state.place == position then CHOSEN else nil,
      onClick = function()
        choose(view, position, place)
      end,
    }, {
      kit.row("top", {
        label.value(`{place.method} {if isShort then "" else place.host}{place.path}`, {
          key = "address",
          fontFamily = style.FONT,
          fontSize = style.TYPE.dense,
          maxWidth = room * share,
        }),
        kit.space(),
        label.quiet(
          kind,
          { key = "kind", color = if isFirst then style.ON else nil, maxWidth = room * (0.98 - share) }
        ),
      }),
      label.quiet(`{place.place} = {place.value}`, { key = "place", fontFamily = style.FONT, maxWidth = room }),
    })
  )
end

local function fact(key: string, words: string, width: number): UiNode
  return ui.row({ key = key, gap = style.GAP.block, align = "center" }, {
    label.cell(width * NAME, "start", label.quiet(noctalia.tr(`find.{key}`))),
    label.value(words, {
      key = "words",
      fontSize = style.TYPE.dense,
      maxWidth = width * (1 - NAME) - style.GAP.block,
    }),
  })
end

local ASKERS: { [string]: string? } =
  { empty = "script", document = "document", script = "file", style = "file", image = "file", iframe = "document" }

local function askerOf(place: views.Place): string
  local asker = noctalia.tr(`find.asker.{ASKERS[place.asker] or "unknown"}`)

  return if place.cookies > 0 then `{asker}, {noctalia.trp("find.cookies", place.cookies)}` else asker
end

local function one(
  view: views.View,
  place: views.Place,
  width: number,
  height: number,
  actions: detail.Actions
): { UiNode }
  local shown = view.state.detail
  local isRead = shown ~= nil and shown.number == place.number
  local taken = style.text(PLACE) + style.text(WHO) + 2 * style.CONTROL.sm + 4 * style.GAP.icon

  return {
    title.draw(noctalia.tr(`find.way.{place.kind}`), {
      kit.button({
        key = "copy",
        glyph = "copy",
        text = noctalia.tr("detail.copy"),
        onClick = function()
          noctalia.copyToClipboard(place.place, "text/plain")
        end,
      }),
    }, width * 0.6),
    label.value(place.place, {
      key = "place",
      fontFamily = style.FONT,
      fontSize = style.TYPE.dense,
      color = "primary",
      maxWidth = width,
      maxLines = 2,
    }),
    kit.code(`around{place.number}`, place.around, width, math.max(style.CONTROL.lg, height - taken)),
    ui.column({ key = "who", gap = style.SPACE.xs, align = "start" }, {
      fact("page", if place.page == "" then "–" else place.page, width),
      fact("type", askerOf(place), width),
    }),
    kit.row(
      "actions",
      detail.tools(shown, actions, isRead, {
        kit.button({
          key = "see",
          glyph = "eye",
          tooltip = noctalia.tr("find.see"),
          onClick = function()
            view.update(function(state)
              state.section, state.typed, state.group = "requests", "", "all"
            end)
          end,
        }),
      })
    ),
  }
end

function M.draw(view: views.View, height: number, actions: detail.Actions): UiNode
  local found = view.state.found
  local top = bar(view)
  local room = height - style.CONTROL.sm - style.GAP.block

  if found == nil or #found.places == 0 then
    local name = if found == nil then "empty" else "none"

    return ui.column({ key = "find", gap = style.GAP.block, align = "stretch" }, {
      top,
      kit.empty("zoom-question", noctalia.tr(`find.{name}`), noctalia.tr(`find.{name}_detail`), view.width, room),
    })
  end

  local left = math.floor(view.width * LIST_SHARE)
  local right = view.width - left - style.GAP.block
  local inner = room - 2 * style.GAP.card
  local isShort = sharesHost(found.places)
  local rows: { UiNode } = {}

  for i, place in found.places do
    rows[i] = row(view, place, i, kit.scrolled(style.inside(left)), isShort)
  end

  local list = style.card("places", {
    title.draw(noctalia.trp("find.count", #found.places)),
    kit.scroll("rows", style.inside(left), inner - style.text(20) - style.GAP.block, style.GAP.mark, rows),
  })
  local place = found.places[view.state.place] or found.places[1]
  local chosen = style.card("place", one(view, place, style.inside(right), inner, actions), style.GAP.icon)
  list.props.width, list.props.height = left, room
  chosen.props.width, chosen.props.height = right, room

  return ui.column({ key = "find", gap = style.GAP.block, align = "stretch" }, {
    top,
    ui.row({ key = "result", gap = style.GAP.block, align = "start" }, { list, chosen }),
  })
end

return table.freeze(M)
