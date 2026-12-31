--!strict
-- The page of the proxies: a table with what the last try of each told, and the form of one.

local browsers = require("../lib/browsers.luau")
local client = require("../lib/client.luau")
local files = require("../lib/files.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local profiles = require("../lib/profiles.luau")
local proxies = require("../lib/proxies.luau")
local rows = require("../ui/rows.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local SLOW = 1500 -- ms
local MOST_ROWS = 200 -- the host draws 256 children, and an open one takes two
local NOTE = 20
local NAME, TIME = 104, 80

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

-- Until one was tried, the table has the addresses, since it knows of no exit.
local function columnsOf(width: number, isTried: boolean): { rows.Column }
  return rows.fit({
    { width = NAME, name = noctalia.tr("proxies.head.name") },
    { width = 0, name = noctalia.tr(if isTried then "proxies.head.exit" else "proxies.head.address"), isQuiet = true },
    { width = TIME, name = noctalia.tr("proxies.head.time"), isEnd = true },
  }, width)
end

local function edit(view: views.View, proxy: proxies.Proxy)
  view.update(function(state)
    state.proxyForm, state.proxyMistake, state.note = table.clone(proxy), nil, nil
  end)
end

local function top(view: views.View): UiNode
  local children = {
    kit.button({
      key = "add",
      text = noctalia.tr("proxies.add"),
      onClick = function()
        edit(view, { id = "", name = "", address = "" })
      end,
    }),
    kit.button({
      key = "paste",
      text = noctalia.tr("proxies.paste"),
      tooltip = noctalia.tr("proxies.paste_detail"),
      onClick = function()
        view.update(function(state)
          M.paste(state, noctalia.clipboardText() or "")
        end)
      end,
    }),
    kit.space(),
  }

  if #view.state.proxies > 0 then
    table.insert(
      children,
      kit.button({
        key = "try",
        text = noctalia.tr("proxies.try_all"),
        variant = "primary",
        onClick = function()
          view.update(function(state)
            state.note = nil
          end)
          view.send("try")
        end,
      })
    )
  end

  return kit.row("top", children)
end

local function timeOf(result: proxies.Result?): rows.Cell
  if result == nil then
    return { words = "" }
  elseif result.isTrying then
    return { words = noctalia.tr("proxies.trying"), color = "on_surface_variant" }
  elseif result.problem then
    return { words = noctalia.tr(`proxies.short.{result.problem}`), color = "error" }
  end

  return { words = text.duration(result.ms), color = if (result.ms or 0) > SLOW then "secondary" else nil }
end

local function exitOf(result: proxies.Result?): string
  if result == nil or result.exit == nil then
    return ""
  end

  return if result.country then `{result.country}, {result.owner}` else result.exit :: string
end

local function item(view: views.View, proxy: proxies.Proxy, columns: { rows.Column }, isTried: boolean): rows.Item
  local isChosen = view.state.proxy == proxy.id
  local result = view.session.proxies[proxy.id]

  return rows.row(
    `proxy:{proxy.id}`,
    columns,
    {
      { words = proxy.name },
      { words = if isTried then exitOf(result) else browsers.proxyName(proxy.address) },
      timeOf(result),
    },
    isChosen,
    function()
      view.update(function(state)
        state.proxy, state.discarding = if isChosen then nil else proxy.id, nil
      end)
    end
  )
end

local function removal(view: views.View, proxy: proxies.Proxy): UiNode
  local isSure = view.state.discarding == proxy.id

  return kit.button({
    key = "remove",
    text = noctalia.tr(if isSure then "proxies.sure" else "proxies.remove"),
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

-- Under the row that is open: what the row has no room for, and what to do with it.
local function opened(view: views.View, proxy: proxies.Proxy, width: number): rows.Item
  local result = view.session.proxies[proxy.id]
  local users = view.state.proxyUsers[proxy.id] or ""
  local facts: { kit.Fact } = {
    { name = noctalia.tr("proxies.head.address"), value = browsers.proxyName(proxy.address) },
  }

  if result and result.problem then
    local words = if result.problem == "other"
      then result.line or ""
      else noctalia.tr(`proxies.problem.{result.problem}`)
    table.insert(facts, { name = noctalia.tr("proxies.problem_name"), value = words })
  elseif result and result.exit then
    table.insert(facts, { name = noctalia.tr("proxies.head.exit"), value = result.exit })
  end

  if users ~= "" then
    table.insert(facts, { name = noctalia.tr("proxies.head.users"), value = users })
  end

  local content = ui.column({ key = "open", gap = style.GAP.icon, align = "stretch" }, {
    kit.facts("facts", width, NAME, facts),
    kit.row("actions", {
      kit.button({
        key = "try",
        text = noctalia.tr("proxies.try"),
        onClick = function()
          view.send("try", proxy.id)
        end,
      }),
      kit.button({
        key = "copy",
        text = noctalia.tr("detail.copy"),
        tooltip = noctalia.tr("proxies.copy"),
        onClick = function()
          noctalia.copyToClipboard(proxy.address, "text/plain")
        end,
      }),
      kit.button({
        key = "edit",
        text = noctalia.tr("proxies.edit"),
        onClick = function()
          edit(view, proxy)
        end,
      }),
      removal(view, proxy),
    }),
  })
  local height = kit.factsHeight(#facts) + style.CONTROL.sm + 2 * style.SPACE.sm

  return rows.item(`open:{proxy.id}`, height, { content }, false)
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

local function form(view: views.View): views.Part
  return {
    key = "form",
    children = {
      field(view, "name", view.width),
      field(view, "address", view.width),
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
    },
    gap = style.GAP.card,
  }
end

function M.draw(view: views.View): { views.Part }
  local list, width = view.state.proxies, view.width

  if view.state.proxyForm then
    return { form(view) }
  end

  local isTried = next(view.session.proxies) ~= nil
  local columns = columnsOf(width, isTried)
  local items: { rows.Item } = {}
  local note = view.state.note or (if #list == 0 then noctalia.tr("proxies.empty") else nil)

  for i, proxy in list do
    if i > MOST_ROWS then
      table.insert(items, rows.words("more", noctalia.trp("proxies.more", #list - MOST_ROWS), width))
      break
    end

    table.insert(items, item(view, proxy, columns, isTried))

    if view.state.proxy == proxy.id then
      table.insert(items, opened(view, proxy, width - tokens.SCROLL_GUTTER))
    end
  end

  local children = { top(view) }

  if note then
    table.insert(children, label.quiet(note, { key = "note", maxWidth = width, maxLines = 2 }))
  end

  if #items > 0 then
    local taken = style.CONTROL.sm + style.SPACE.sm + rows.headingHeight() + style.text(NOTE)
    table.insert(
      children,
      ui.column({ key = "table", width = width, align = "stretch" }, {
        rows.heading(columns),
        rows.list("rows", width, view.height - taken, items),
      })
    )
  end

  return { { key = "proxies", children = children, gap = style.SPACE.sm } }
end

return table.freeze(M)
