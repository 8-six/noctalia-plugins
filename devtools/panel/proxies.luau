--!strict
-- The page of the proxies: a table with what the last try of each told, and the form of one.

local browsers = require("../lib/browsers.luau")
local client = require("../lib/client.luau")
local files = require("../lib/files.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local profiles = require("../lib/profiles.luau")
local proxies = require("../lib/proxies.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

type Columns = { name: number, address: number, exit: number, time: number, users: number }

local ROW, PADDING, RADIUS = 28, 6, 6
local TIME = 84
local NAME, ADDRESS, EXIT = 0.2, 0.31, 0.29 -- of what the time leaves
local SLOW = 1500 -- ms
local MOST_ROWS = 250 -- the host draws 256
local CHOSEN = "primary/0.14"

local M = {}

-- Which profiles go out through each proxy, by the id of the proxy.
local function usersOf(list: { proxies.Proxy }): { [string]: string }
  local users: { [string]: string } = {}
  local known = profiles.list(storage.read(files.PROFILES))

  for _, proxy in list do
    local names: { string } = {}

    for _, profile in known do
      if profile.proxy == proxy.address then
        table.insert(names, profile.name)
      end
    end

    users[proxy.id] = table.concat(names, ", ")
  end

  return users
end

function M.load(state: views.State)
  state.proxies = proxies.list(storage.read(files.PROXIES))
  state.proxyUsers = usersOf(state.proxies)
end

local function keep(state: views.State)
  storage.write(files.PROXIES, state.proxies)
  state.proxyUsers = usersOf(state.proxies)
  client.send("proxies")
end

function M.paste(state: views.State, pasted: string)
  local added, wrong = proxies.paste(state.proxies, pasted)
  local words = noctalia.trp("proxies.added", added)
  state.note = if wrong > 0 then `{words} {noctalia.trp("proxies.wrong", wrong)}` else words

  if added > 0 then
    keep(state)
  end
end

-- Says whether the form can close.
function M.save(state: views.State): boolean
  local proxy = state.proxyForm

  if proxy == nil then
    return true
  end

  state.proxyMistake = proxies.mistake(proxy)

  if state.proxyMistake then
    return false
  end

  state.proxy = proxies.save(state.proxies, proxy)
  state.proxyForm = nil
  keep(state)

  return true
end

local function columnsOf(width: number): Columns
  local time = style.text(TIME)
  local rest = width - 2 * PADDING - 4 * style.GAP.icon - time
  local name, address, exit = rest * NAME // 1, rest * ADDRESS // 1, rest * EXIT // 1

  return { name = name, address = address, exit = exit, time = time, users = rest - name - address - exit }
end

local function edit(view: views.View, proxy: proxies.Proxy)
  view.update(function(state)
    state.proxyForm, state.proxyMistake, state.note = table.clone(proxy), nil, nil
  end)
end

local function adding(view: views.View): { UiNode }
  return {
    kit.button({
      key = "add",
      glyph = "plus",
      text = noctalia.tr("proxies.add"),
      variant = "primary",
      onClick = function()
        edit(view, { id = "", name = "", address = "" })
      end,
    }),
    kit.button({
      key = "paste",
      glyph = "clipboard",
      text = noctalia.tr("proxies.paste"),
      tooltip = noctalia.tr("proxies.paste_detail"),
      onClick = function()
        view.update(function(state)
          M.paste(state, noctalia.clipboardText() or "")
        end)
      end,
    }),
  }
end

local function top(view: views.View): UiNode
  local children = adding(view)
  local triedAt = view.session.triedAt
  local words = view.state.note
    or (if triedAt then noctalia.tr("proxies.tried", { time = text.since(triedAt) }) else "")

  table.insert(children, kit.space())
  table.insert(children, label.quiet(words, { key = "note", maxWidth = view.width * 0.4 }))
  table.insert(
    children,
    kit.button({
      key = "try",
      glyph = "refresh",
      text = noctalia.tr("proxies.try_all"),
      onClick = function()
        view.update(function(state)
          state.note = nil
        end)
        view.send("try")
      end,
    })
  )

  return kit.row("top", children)
end

local function head(columns: Columns): UiNode
  local function cell(key: string, width: number, justify: "start" | "end"): UiNode
    return label.cell(width, justify, label.quiet(noctalia.tr(`proxies.head.{key}`), { maxWidth = width }))
  end

  return ui.row({ key = "head", paddingH = PADDING + tokens.SCROLL_INSET.x, gap = style.GAP.icon, align = "center" }, {
    cell("name", columns.name, "start"),
    cell("address", columns.address, "start"),
    cell("exit", columns.exit, "start"),
    cell("time", columns.time, "end"),
    cell("users", columns.users, "end"),
  })
end

local function timeOf(result: proxies.Result?): (string, string?)
  if result == nil then
    return "–", "on_surface_variant"
  elseif result.isTrying then
    return noctalia.tr("proxies.trying"), "on_surface_variant"
  elseif result.problem then
    return noctalia.tr(`proxies.short.{result.problem}`), "error"
  end

  local ms = result.ms or 0

  return text.duration(ms), if ms > SLOW then "secondary" else style.ON
end

local function exitOf(result: proxies.Result?): string
  if result == nil or result.exit == nil then
    return "–"
  end

  return if result.country then `{result.country} · {result.owner}` else result.exit :: string
end

local function row(view: views.View, proxy: proxies.Proxy, columns: Columns): UiNode
  local isChosen = view.state.proxy == proxy.id
  local result = view.session.proxies[proxy.id]
  local time, color = timeOf(result)
  local users = view.state.proxyUsers[proxy.id] or ""

  return lit.on(
    `proxy:{proxy.id}`,
    ui.row({
      key = `row{proxy.id}`,
      height = style.text(ROW),
      paddingH = PADDING,
      gap = style.GAP.icon,
      radius = style.softened(RADIUS),
      fill = if isChosen then CHOSEN else nil,
      align = "center",
      onClick = function()
        view.update(function(state)
          state.proxy, state.discarding = if isChosen then nil else proxy.id, nil
        end)
      end,
    }, {
      label.cell(columns.name, "start", label.value(proxy.name, { fontWeight = "semibold" })),
      label.cell(
        columns.address,
        "start",
        label.quiet(browsers.proxyName(proxy.address), { fontFamily = style.FONT, fontSize = style.TYPE.dense })
      ),
      label.cell(columns.exit, "start", label.value(exitOf(result))),
      label.cell(columns.time, "end", label.value(time, { color = color })),
      label.cell(columns.users, "end", label.quiet(if users == "" then "–" else users)),
    })
  )
end

local function removal(view: views.View, proxy: proxies.Proxy): UiNode
  local isSure = view.state.discarding == proxy.id

  return kit.button({
    key = "remove",
    glyph = "trash",
    text = if isSure then noctalia.tr("proxies.sure") else nil,
    tooltip = if isSure then nil else noctalia.tr("proxies.remove"),
    variant = if isSure then "destructive" else "outline",
    onClick = function()
      view.update(function(state)
        state.discarding = if isSure then nil else proxy.id

        if isSure then
          proxies.remove(state.proxies, proxy.id)
          keep(state)
        end
      end)
    end,
  })
end

-- Under the row that is open: what to do with it, and more of what the try told.
local function opened(view: views.View, proxy: proxies.Proxy, width: number): UiNode
  local result = view.session.proxies[proxy.id]
  local words = ""

  if result and result.problem then
    words = if result.problem == "other" then result.line or "" else noctalia.tr(`proxies.problem.{result.problem}`)
  elseif result and result.exit then
    words = noctalia.tr("proxies.exit", { address = result.exit })
  end

  return ui.column({ key = `open{proxy.id}`, gap = style.GAP.icon, paddingH = PADDING, align = "stretch" }, {
    label.quiet(words, { key = "words", maxWidth = width - 2 * PADDING, maxLines = 2, visible = words ~= "" }),
    kit.row("actions", {
      kit.button({
        key = "try",
        glyph = "refresh",
        text = noctalia.tr("proxies.try"),
        onClick = function()
          view.send("try", proxy.id)
        end,
      }),
      kit.button({
        key = "copy",
        glyph = "copy",
        tooltip = noctalia.tr("proxies.copy"),
        onClick = function()
          noctalia.copyToClipboard(proxy.address, "text/plain")
        end,
      }),
      kit.button({
        key = "edit",
        glyph = "pencil",
        tooltip = noctalia.tr("proxies.edit"),
        onClick = function()
          edit(view, proxy)
        end,
      }),
      removal(view, proxy),
    }),
  })
end

local function field(view: views.View, name: "name" | "address", width: number): UiNode
  local proxy: any = view.state.proxyForm

  return kit.field(
    name,
    noctalia.tr(`proxies.form.{name}`),
    ui.input({
      key = "input",
      value = proxy[name],
      placeholder = noctalia.tr(`proxies.form.{name}_example`),
      controlSize = "sm",
      onChange = function(typed)
        proxy[name] = typed
      end,
    }),
    width,
    if view.state.proxyMistake == name
      then noctalia.tr(`proxies.mistake.{name}`)
      else noctalia.tr(`proxies.form.{name}_hint`)
  )
end

local function form(view: views.View): UiNode
  local width = style.inside(view.width)

  return style.card("form", {
    field(view, "name", width),
    field(view, "address", width),
    kit.row("save", {
      kit.space(),
      kit.button({
        key = "save",
        text = noctalia.tr("form.save"),
        variant = "primary",
        onClick = function()
          view.update(function(state)
            if M.save(state) and state.proxy then
              view.send("try", state.proxy)
            end
          end)
        end,
      }),
    }),
  }, style.GAP.card)
end

function M.draw(view: views.View): UiNode
  local list = view.state.proxies

  if view.state.proxyForm then
    return form(view)
  elseif #list == 0 then
    return kit.empty(
      "route",
      noctalia.tr("proxies.empty"),
      view.state.note or noctalia.tr("proxies.empty_detail"),
      view.width,
      view.height,
      kit.row("adding", adding(view))
    )
  end

  local inner = kit.scrolled(style.inside(view.width))
  local columns = columnsOf(inner)
  local rows: { UiNode } = {}

  for i, proxy in list do
    if i > MOST_ROWS then
      local words = noctalia.trp("proxies.more", #list - MOST_ROWS)
      table.insert(rows, label.quiet(words, { key = "more", maxWidth = inner }))
      break
    end

    table.insert(rows, row(view, proxy, columns))

    if view.state.proxy == proxy.id then
      table.insert(rows, opened(view, proxy, inner))
    end
  end

  local listed = style.card("table", {
    head(columns),
    ui.column({ key = "list", flexGrow = 1, align = "stretch" }, {
      ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.mark, align = "stretch" }, rows),
    }),
  }, style.GAP.icon)
  listed.props.width = view.width
  listed.props.height = view.height - style.CONTROL.sm - style.GAP.block

  return ui.column({ key = "proxies", width = view.width, gap = style.GAP.block, align = "stretch" }, {
    top(view),
    listed,
  })
end

return table.freeze(M)
