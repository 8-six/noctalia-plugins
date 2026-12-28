--!strict
-- "Add card": from a Grafana dashboard, found by link or by name, or from a query you write.

local connections = require("./connections.luau")
local context = require("./context.luau")
local dashboard = require("../lib/dashboard.luau")
local footer = require("./footer.luau")
local kit = require("../ui/kit.luau")
local picker = require("./picker.luau")
local queryform = require("./queryform.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Panel = context.Panel
type PanelEntry = dashboard.PanelEntry
type Listing = { uid: string, title: string, url: string, connection: string, panels: { PanelEntry } }

type Form = {
  tab: "grafana" | "query",
  typed: string, -- a link, or what to search for
  problem: string?,
  missingBase: string?, -- a link to a Grafana with no connection yet
  isBusy: boolean, -- importing
  opening: string?, -- the uid of the dashboard whose panels are on their way
  isSearching: boolean,
  isRejected: boolean, -- the login of the connection does not work
  connection: string?,
  dashboards: { any }?,
  listing: Listing?,
  chosen: { [number]: boolean },
  hovered: string?, -- the row under the pointer
}

local ROW = style.CONTROL.lg + style.SPACE.xs
local CONNECTION_WIDTH = 220
local SKELETONS = 5
local HOVER, CLEAR = "on_surface/0.08", "on_surface/0"

local M = {}

local forms: { [Panel]: Form } = setmetatable({}, { __mode = "k" }) :: any

local function formOf(self: Panel): Form
  local known = forms[self]

  if known then
    return known
  end

  local first = if self.config then self.config.connections[1] else nil
  local form: Form = {
    tab = "grafana",
    typed = "",
    isBusy = false,
    isSearching = false,
    isRejected = false,
    connection = if first then first.id else nil,
    chosen = {},
  }
  forms[self] = form

  return form
end

local function finish(self: Panel, reply: types.Reply)
  local ids: { string } = util.asTable(reply.cards)
  forms[self] = nil
  context.go(self, "grid")
  local message = noctalia.trp("add.done", #ids)

  if #util.asTable(reply.problems) > 0 then
    message ..= ` {noctalia.trp("add.problems", #reply.problems)}`
  end

  if reply.relativized then
    message ..= ` {noctalia.tr("add.relativized")}`
  end

  context.say(self, message)

  if ids[1] then
    context.reveal(self, ids[1])
  end
end

local function fail(form: Form, reply: types.Reply)
  if reply.error == "need_connection" then
    form.missingBase = tostring(reply.base)
  else
    form.problem = text.replyError(reply)
  end
end

local function import(self: Panel, form: Form, args: any)
  form.isBusy, form.problem, form.missingBase = true, nil, nil

  context.send(self, "card.import", args, function(reply)
    form.isBusy = false

    if reply.ok and reply.choose then
      form.chosen = {}
      form.listing = {
        uid = tostring(reply.uid),
        title = tostring(reply.dashboardTitle or ""),
        url = args.url,
        connection = tostring(reply.connection),
        panels = util.asTable(reply.panels),
      }
    elseif reply.ok then
      finish(self, reply)
    else
      fail(form, reply)
    end
  end)

  context.invalidate(self)
end

-- Starts an import from outside: the launcher, IPC or a new connection.
function M.importLink(self: Panel, url: string)
  forms[self] = nil
  local form = formOf(self)
  form.typed = url
  context.go(self, "add")
  import(self, form, { url = url })
end

function M.setTab(self: Panel, tab: string)
  local form = formOf(self)
  form.tab = if tab == "query" then "query" else "grafana"
  form.listing, form.problem = nil, nil
  self.preview = nil
  self.revision += 1

  if form.tab == "query" then
    queryform.resume(self)
  end

  context.invalidate(self)
end

local function addedPanels(self: Panel, uid: string): { [number]: boolean }
  local added: { [number]: boolean } = {}

  for _, card in if self.config then self.config.cards else {} do
    if card.source.uid == uid and card.source.panelId then
      added[card.source.panelId] = true
    end
  end

  return added
end

local function hoverOf(self: Panel, form: Form, key: string): (string, string) -> ()
  return function(state, _: string)
    if state == "true" then
      form.hovered = key
    elseif form.hovered == key then
      form.hovered = nil
    end

    context.invalidate(self)
  end
end

local function panelRow(self: Panel, form: Form, entry: PanelEntry, isAdded: boolean, width: number): UiNode
  local key = `panel{entry.id}`
  local isChosen = form.chosen[entry.id] == true
  local kind = if picker.GLYPHS[entry.type] then noctalia.tr(`type.{entry.type}`) else entry.type
  local detail = if not entry.isSupported
    then noctalia.tr("add.unsupported", { type = kind })
    elseif isAdded then `{kind} · {noctalia.tr("add.already")}`
    else kind

  return ui.row({
    key = key,
    width = width,
    height = style.text(ROW),
    gap = style.SPACE.md,
    paddingH = style.SPACE.md,
    align = "center",
    radius = style.radius(style.RADIUS.md),
    fill = if isChosen then "primary/0.14" elseif form.hovered == key and entry.isSupported then HOVER else CLEAR,
    onHover = hoverOf(self, form, key),
    opacity = if entry.isSupported then 1 else 0.5,
    onClick = if entry.isSupported
      then function()
        form.chosen[entry.id] = if isChosen then nil else true
        context.invalidate(self)
      end
      else nil,
  }, {
    ui.glyph({
      name = if isChosen then "square-check-filled" else "square",
      color = if isChosen then "primary" else "on_surface_variant",
    }),
    ui.glyph({ name = picker.GLYPHS[entry.type] or "puzzle-off", color = "on_surface_variant" }),
    ui.label({
      text = entry.title,
      fontSize = style.TYPE.body,
      color = if isAdded and not isChosen then "on_surface_variant" else nil,
      flexGrow = 1,
      maxLines = 1,
    }),
    ui.label({ text = detail, fontSize = style.TYPE.mini, color = "on_surface_variant" }),
  })
end

local function chosenIds(form: Form, listing: Listing): { number }
  local ids: { number } = {}

  for _, entry in listing.panels do
    if form.chosen[entry.id] then
      table.insert(ids, entry.id)
    end
  end

  return ids
end

-- Every panel that is not a card yet.
local function chooseAll(self: Panel, form: Form, listing: Listing, isOn: boolean)
  local added = addedPanels(self, listing.uid)
  form.chosen = {}

  for _, entry in listing.panels do
    if isOn and entry.isSupported and not added[entry.id] then
      form.chosen[entry.id] = true
    end
  end

  context.invalidate(self)
end

local function listingFooter(self: Panel, form: Form, listing: Listing, ids: { number }): UiNode
  local label = if form.isBusy
    then noctalia.tr("add.importing")
    elseif #ids == 0 then noctalia.tr("add.import")
    else noctalia.trp("add.import_n", #ids)

  return footer.draw({
    kit.button("back", noctalia.tr("add.other"), "arrow-left", "outline", function()
      form.listing = nil
      context.invalidate(self)
    end),
  }, {
    kit.button("import", label, "download", "primary", function()
      import(self, form, { url = listing.url, connection = listing.connection, panels = ids })
    end, #ids > 0 and not form.isBusy),
  })
end

local function drawListing(self: Panel, form: Form, listing: Listing): UiNode
  local added = addedPanels(self, listing.uid)
  local rows: { UiNode } = {}

  for _, entry in listing.panels do
    table.insert(rows, panelRow(self, form, entry, added[entry.id] == true, kit.paneRoom(self.width)))
  end

  local ids = chosenIds(form, listing)
  local hasSome, hasNew = #ids > 0, false

  for _, entry in listing.panels do
    hasNew = hasNew or (entry.isSupported and not added[entry.id])
  end

  return ui.column({ key = "listing", flexGrow = 1, gap = style.SPACE.md }, {
    ui.row({ key = "heading", height = style.CONTROL.md, gap = style.SPACE.sm, align = "center" }, {
      ui.label({
        text = noctalia.tr("add.choose", { title = listing.title }),
        fontWeight = "semibold",
        flexGrow = 1,
        maxLines = 1,
      }),
      kit.button("all", noctalia.tr(if hasSome then "add.none" else "add.all"), nil, "ghost", function()
        chooseAll(self, form, listing, not hasSome)
      end, hasSome or hasNew),
    }),
    kit.pane("panels", self.width, style.SPACE.xs, rows),
    listingFooter(self, form, listing, ids),
  })
end

local function isLink(typed: string): boolean
  return string.match(typed, "^%s*https?://%S") ~= nil
end

local function search(self: Panel, form: Form)
  form.isSearching, form.problem, form.isRejected = true, nil, false
  local wanted, connection = form.typed, form.connection

  context.send(self, "browse.dashboards", { connection = connection, query = wanted }, function(reply)
    if form.typed ~= wanted or form.connection ~= connection then
      return
    end

    form.isSearching = false

    if reply.ok then
      form.dashboards = util.asTable(reply.dashboards)
    else
      form.dashboards, form.problem = {}, text.replyError(reply)
      form.isRejected = reply.error == "auth"
    end
  end)

  context.invalidate(self)
end

local function readTyped(self: Panel, form: Form, value: string)
  form.typed = value
  form.problem, form.missingBase = nil, nil
  form.isSearching, form.isBusy, form.opening = false, false, nil

  if not isLink(value) and form.connection then
    search(self, form)
  end

  context.invalidate(self)
end

local function sourceRow(self: Panel, form: Form): UiNode
  local width = self.width
  local inputWidth = if form.connection then width - CONNECTION_WIDTH - style.SPACE.md else width

  local input = kit.input(`source{self.revision}`, form.typed, noctalia.tr("add.source_ph"), function(value)
    readTyped(self, form, value)
  end, {
    focus = true,
    onSubmit = function()
      if isLink(form.typed) then
        import(self, form, { url = form.typed })
      end
    end,
  })

  local children = { kit.field(noctalia.tr("add.source"), input, noctalia.tr("add.source_hint"), nil, inputWidth) }

  if form.connection then
    local connection = picker.connections(self, form.connection, function(id)
      form.connection, form.dashboards, form.opening = id, nil, nil
      context.invalidate(self)
    end)

    table.insert(children, kit.field(noctalia.tr("add.connection"), connection, nil, nil, CONNECTION_WIDTH))
  end

  return kit.columns(children)
end

local function openDashboard(self: Panel, form: Form, uid: string)
  form.opening, form.problem = uid, nil

  context.send(self, "browse.panels", { connection = form.connection, uid = uid }, function(reply)
    -- Another one was clicked, or something else was typed.
    if form.opening ~= uid then
      return
    end

    form.opening = nil

    if not reply.ok then
      form.problem = text.replyError(reply)
      return
    end

    form.chosen = {}
    form.listing = {
      uid = uid,
      title = tostring(reply.dashboardTitle or ""),
      url = tostring(reply.url),
      connection = form.connection or "",
      panels = util.asTable(reply.panels),
    }
  end)

  context.invalidate(self)
end

local function dashboardRow(self: Panel, form: Form, entry: any, width: number): UiNode
  local key = `dashboard{entry.uid}`

  return ui.row({
    key = key,
    width = width,
    height = style.text(ROW),
    gap = style.SPACE.md,
    paddingH = style.SPACE.md,
    align = "center",
    radius = style.radius(style.RADIUS.md),
    fill = if form.hovered == key then HOVER else CLEAR,
    onHover = hoverOf(self, form, key),
    onClick = function()
      openDashboard(self, form, entry.uid)
    end,
  }, {
    ui.glyph({ name = "layout-dashboard", color = "primary" }),
    ui.label({ text = entry.title, fontSize = style.TYPE.body, flexGrow = 1, maxLines = 1 }),
    ui.label({
      text = util.asText(entry.folder) or "",
      fontSize = style.TYPE.mini,
      color = "on_surface_variant",
    }),
    if form.opening == entry.uid
      then ui.label({
        text = noctalia.tr("add.opening"),
        fontSize = style.TYPE.mini,
        color = "on_surface_variant",
      })
      else ui.glyph({ name = "chevron-right", color = "on_surface_variant" }),
  })
end

local function dashboardRows(self: Panel, form: Form, width: number): { UiNode }
  local rows: { UiNode } = {}

  for _, entry in form.dashboards or {} do
    table.insert(rows, dashboardRow(self, form, entry, width))
  end

  if #rows > 0 or form.problem then
    return rows
  end

  if form.isSearching then
    for i = 1, SKELETONS do
      local fill = `on_surface/{0.08 - i * 0.012}`
      table.insert(
        rows,
        ui.box({
          key = `wait{i}`,
          height = style.text(ROW),
          radius = style.radius(style.RADIUS.md),
          fill = fill,
        })
      )
    end
  elseif form.connection then
    table.insert(rows, kit.empty("search", noctalia.tr("browse.none"), noctalia.tr("browse.none_hint"), nil, width))
  else
    table.insert(rows, kit.empty("link", noctalia.tr("add.paste"), noctalia.tr("add.paste_hint"), nil, width))
  end

  return rows
end

local function drawLink(self: Panel, form: Form): UiNode
  local label = noctalia.tr(if form.isBusy then "add.importing" else "add.import")

  local button = kit.button("import", label, "download", "primary", function()
    import(self, form, { url = form.typed })
  end, not form.isBusy)

  return kit.empty("link", noctalia.tr("add.link_title"), noctalia.tr("add.link_hint"), button, self.width)
end

-- What went wrong, with the way out when there is one.
local function problemBanner(self: Panel, form: Form, problem: string): UiNode
  local connection = if form.isRejected and form.connection then context.findConnection(self, form.connection) else nil
  local actions: { UiNode } = {}

  if connection then
    actions[1] = kit.button("fix", noctalia.tr("card.fix_connection"), "plug-connected", "outline", function()
      forms[self] = nil
      connections.edit(self, connection, "add")
    end)
  end

  return kit.banner("problem", problem, "alert-triangle", "error", self.width, actions)
end

local function drawSource(self: Panel, form: Form): UiNode
  local width = self.width
  local children = { sourceRow(self, form) }

  if form.problem then
    table.insert(children, problemBanner(self, form, form.problem))
  end

  local base = form.missingBase

  if base then
    local create = kit.button("create", noctalia.tr("add.create_conn"), nil, "primary", function()
      connections.edit(self, nil, "add", base)
    end)

    local message = noctalia.tr("add.need_conn", { base = base })
    table.insert(children, kit.banner("missing", message, "plug-connected", "primary", width, { create }))
  end

  -- Without its connection the link cannot be imported, and the banner has the button for that.
  if base then
    return ui.column({ key = "source", flexGrow = 1, gap = style.SPACE.md }, children)
  end

  if isLink(form.typed) then
    table.insert(children, drawLink(self, form))
  elseif not form.isRejected then
    if form.dashboards == nil and not form.isSearching and form.connection then
      search(self, form)
    end

    table.insert(
      children,
      kit.pane("dashboards", width, style.SPACE.xs, dashboardRows(self, form, kit.paneRoom(width)))
    )
  end

  return ui.column({ key = "source", flexGrow = 1, gap = style.SPACE.md }, children)
end

function M.draw(self: Panel): UiNode
  local form = formOf(self)
  local content: UiNode

  if form.listing then
    content = drawListing(self, form, form.listing)
  elseif form.tab == "query" then
    content = queryform.draw(self, function(reply)
      finish(self, reply)
    end)
  else
    content = drawSource(self, form)
  end

  local tabs = kit.tabs(
    "tabs",
    {
      { value = "grafana", label = noctalia.tr("add.tab_grafana"), glyph = "layout-dashboard" },
      { value = "query", label = noctalia.tr("add.tab_query"), glyph = "code" },
    },
    form.tab,
    function(tab)
      M.setTab(self, tab)
    end,
    self.width
  )

  return ui.column({ flexGrow = 1, gap = style.SPACE.md }, { ui.row({ key = "tabs" }, { tabs }), content })
end

return table.freeze(M)
