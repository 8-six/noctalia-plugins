--!strict
-- The saved requests by folder, what brings in others, and the environment whose variables they use.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local requests = require("../lib/requests.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

type Actions = {
  open: (request: requests.Request) -> (),
  remove: (id: string) -> (),
  importClipboard: () -> (),
  importFile: (path: string) -> (),
  keep: () -> (),
}

local ROW, RADIUS, PADDING = 28, 6, 6
local METHOD = 44
local EDITOR = 96
local CHOSEN = "primary/0.14"

local M = {}

local function row(view: views.View, request: requests.Request, width: number, actions: Actions): UiNode
  local isOpen = view.state.book.draft.id == request.id
  local room = width - METHOD - 2 * PADDING - style.GAP.icon
  local id = `request{request.id}`
  local children: { UiNode } = {
    label.cell(
      METHOD,
      "start",
      label.quiet(string.sub(request.method, 1, 5), {
        fontFamily = style.FONT,
        fontSize = style.TYPE.mini,
        color = if request.method == "GET" then style.ON else "primary",
      })
    ),
    label.value(if request.name == "" then request.url else request.name, {
      key = "name",
      fontSize = style.TYPE.dense,
      maxWidth = if isOpen then room - style.CONTROL.sm else room,
    }),
  }

  if isOpen then
    table.insert(children, kit.space())
    table.insert(
      children,
      kit.button({
        key = "remove",
        glyph = "trash",
        variant = "ghost",
        tooltip = noctalia.tr("client.remove"),
        onClick = function()
          actions.remove(request.id)
        end,
      })
    )
  end

  return lit.on(
    id,
    ui.row({
      key = id,
      width = width,
      height = math.max(style.text(ROW), if isOpen then style.CONTROL.sm else 0),
      paddingH = PADDING,
      gap = style.GAP.icon,
      radius = style.softened(RADIUS),
      fill = if isOpen then CHOSEN else nil,
      align = "center",
      onClick = function()
        actions.open(request)
      end,
    }, children)
  )
end

local function importer(view: views.View, width: number, actions: Actions): UiNode
  return ui.column({ key = "importer", width = width, gap = style.GAP.icon, align = "stretch" }, {
    kit.button({
      key = "clipboard",
      glyph = "clipboard",
      text = noctalia.tr("client.clipboard"),
      onClick = actions.importClipboard,
    }),
    ui.input({
      key = "file",
      placeholder = noctalia.tr("client.file"),
      controlSize = "sm",
      onChange = function(typed)
        view.state.path = typed
      end,
      onSubmit = function(typed)
        actions.importFile(typed)
      end,
    }),
    label.quiet(noctalia.tr("client.import_detail"), {
      key = "detail",
      fontSize = style.TYPE.mini,
      maxWidth = width,
      maxLines = 4,
    }),
  })
end

local function chosen(book: requests.Book): requests.Environment?
  for _, environment in book.environments do
    if environment.name == book.environment then
      return environment
    end
  end

  return nil
end

local function editor(view: views.View, width: number, actions: Actions): UiNode
  local book = view.state.book
  local environment = chosen(book)
  local name = book.environment

  return ui.column({ key = `editor{name}`, width = width, gap = style.GAP.icon, align = "stretch" }, {
    ui.input({
      key = "name",
      value = name,
      placeholder = noctalia.tr("client.environment_name"),
      controlSize = "sm",
      onSubmit = function(typed)
        local wanted = noctalia.string.trim(typed)

        if wanted ~= "" then
          view.update(function()
            if environment then
              environment.name = wanted
            else
              table.insert(book.environments, { name = wanted, values = "" })
            end

            book.environment = wanted
          end)
          actions.keep()
        end
      end,
    }),
    if environment
      then ui.input({
        key = "values",
        value = environment.values,
        placeholder = "base=https://example.com",
        multiline = true,
        height = EDITOR,
        fontSize = style.TYPE.dense,
        onChange = function(typed)
          environment.values = typed
          actions.keep()
        end,
      })
      else label.quiet(noctalia.tr("client.environment_hint"), { key = "hint", maxWidth = width, maxLines = 3 }),
  })
end

local function environments(view: views.View, width: number, actions: Actions): UiNode
  local book = view.state.book
  local ids, names = { "" }, { noctalia.tr("client.no_environment") }

  for _, environment in book.environments do
    table.insert(ids, environment.name)
    table.insert(names, environment.name)
  end

  return kit.row("environments", {
    ui.row({ key = "pick", width = width - style.CONTROL.sm - style.GAP.icon }, {
      ui.select({
        key = "select",
        options = names,
        selectedIndex = (table.find(ids, book.environment) or 1) - 1,
        controlSize = "sm",
        flexGrow = 1,
        onChange = function(index)
          view.update(function()
            book.environment = ids[(tonumber(index) or 0) + 1] or ""
          end)
          actions.keep()
        end,
      }),
    }),
    ui.button({
      key = "edit",
      glyph = "pencil",
      variant = "outline",
      selected = view.state.isEditingEnvironment,
      controlSize = "sm",
      tooltip = noctalia.tr("client.edit_environment"),
      onClick = function()
        view.update(function(state)
          state.isEditingEnvironment = not state.isEditingEnvironment
        end)
      end,
    }),
  })
end

function M.draw(view: views.View, width: number, actions: Actions): UiNode
  local padding = style.SPACE.sm
  local room = width - 2 * padding
  local inner = kit.scrolled(room)
  local rows: { UiNode } = {}
  local children: { UiNode } = {
    kit.row("top", {
      kit.button({
        key = "new",
        glyph = "plus",
        text = noctalia.tr("client.new"),
        onClick = function()
          actions.open(requests.new())
        end,
      }),
      kit.space(),
      ui.button({
        key = "import",
        glyph = "file-import",
        variant = "outline",
        selected = view.state.isImporting,
        controlSize = "sm",
        tooltip = noctalia.tr("client.import"),
        onClick = function()
          view.update(function(state)
            state.isImporting = not state.isImporting
          end)
        end,
      }),
    }),
  }

  if view.state.isImporting then
    table.insert(children, importer(view, room, actions))
  end

  for _, folder in requests.folders(view.state.book) do
    if folder.name ~= "" then
      table.insert(
        rows,
        label.value(folder.name, { key = `folder{folder.name}`, fontWeight = "semibold", maxWidth = inner })
      )
    end

    for _, request in folder.requests do
      table.insert(rows, row(view, request, inner, actions))
    end
  end

  if #rows == 0 then
    rows[1] = label.quiet(noctalia.tr("client.empty"), { key = "empty", maxWidth = inner, maxLines = 4 })
  end

  table.insert(
    children,
    ui.column({ key = "list", flexGrow = 1, align = "stretch" }, {
      ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.mark, align = "start" }, rows),
    })
  )

  if view.state.isEditingEnvironment then
    table.insert(children, editor(view, room, actions))
  end

  table.insert(children, environments(view, room, actions))
  local card = style.card("collection", children, style.GAP.icon)
  card.props.width, card.props.height, card.props.padding = width, view.height, padding

  return card
end

return table.freeze(M)
