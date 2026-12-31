--!strict
-- The saved requests by folder, what brings in others, and the environment whose variables they use.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local picker = require("./picker.luau")
local requests = require("../lib/requests.luau")
local rows = require("../ui/rows.luau")
local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

type Actions = {
  open: (request: requests.Request) -> (),
  remove: (id: string) -> (),
  importClipboard: () -> (),
  importFile: (path: string) -> (),
  keep: () -> (),
}

local METHOD = 44
local EDITOR, IMPORTER = 96, 130 -- how high they are
local MOST = 240 -- rows, since the host draws 256

local M = {}

local function item(view: views.View, request: requests.Request, width: number, actions: Actions): rows.Item
  local isOpen = view.state.book.draft.id == request.id
  local room = width - style.text(METHOD) - style.SPACE.sm - (if isOpen then style.CONTROL.sm + style.SPACE.sm else 0)
  local children: { UiNode } = {
    label.cell(
      style.text(METHOD),
      "start",
      label.quiet(string.sub(request.method, 1, 5), { fontFamily = style.FONT, fontSize = style.TYPE.mini })
    ),
    label.value(if request.name == "" then request.url else request.name, {
      key = "name",
      fontSize = style.TYPE.dense,
      maxWidth = room,
    }),
  }

  if isOpen then
    table.insert(children, kit.space())
    table.insert(
      children,
      kit.icon("remove", "trash", noctalia.tr("client.remove"), function()
        actions.remove(request.id)
      end)
    )
  end

  return rows.item(
    `request{request.id}`,
    if isOpen then style.CONTROL.sm else rows.lines(1),
    children,
    isOpen,
    function()
      actions.open(request)
    end
  )
end

local function importer(view: views.View, width: number, actions: Actions): UiNode
  return ui.column({ key = "importer", width = width, gap = style.GAP.icon, align = "stretch" }, {
    kit.button({
      key = "clipboard",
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
      then kit.editor("values", environment.values, "base=https://example.com", width, EDITOR, function(typed)
        environment.values = typed
        actions.keep()
      end)
      else label.quiet(noctalia.tr("client.environment_hint"), { key = "hint", maxWidth = width, maxLines = 3 }),
  })
end

local function environments(view: views.View, width: number, actions: Actions): { UiNode }
  local book = view.state.book
  local ids, names = { "" }, { noctalia.tr("client.no_environment") }

  for _, environment in book.environments do
    table.insert(ids, environment.name)
    table.insert(names, environment.name)
  end

  local pick: picker.Pick = {
    key = "environment",
    width = width - style.CONTROL.sm - style.GAP.icon,
    names = names,
    ids = ids,
    chosen = book.environment,
    onPick = function(id)
      view.update(function()
        book.environment = id
      end)
      actions.keep()
    end,
  }
  local children: { UiNode } = {}
  table.insert(children, picker.choices(view, pick) :: any)
  table.insert(
    children,
    kit.row("environments", {
      picker.draw(view, pick),
      kit.toggle("edit", "pencil", noctalia.tr("client.edit_environment"), view.state.isEditingEnvironment, function()
        view.update(function(state)
          state.isEditingEnvironment = not state.isEditingEnvironment
        end)
      end),
    })
  )

  return children
end

local function itemsOf(view: views.View, width: number, actions: Actions): { rows.Item }
  local items: { rows.Item } = {}

  for _, folder in requests.folders(view.state.book) do
    if folder.name ~= "" then
      table.insert(items, rows.words(`folder{folder.name}`, folder.name, width))
    end

    for _, request in folder.requests do
      if #items < MOST then
        table.insert(items, item(view, request, width, actions))
      end
    end
  end

  if #items == 0 then
    items[1] = rows.words("empty", noctalia.tr("client.empty"), width)
  end

  return items
end

function M.draw(view: views.View, width: number, height: number, actions: Actions): UiNode
  local state = view.state
  local children: { UiNode } = {
    kit.row("top", {
      kit.button({
        key = "new",
        text = noctalia.tr("client.new"),
        onClick = function()
          actions.open(requests.new())
        end,
      }),
      kit.button({
        key = "import",
        text = noctalia.tr("client.import"),
        variant = if state.isImporting then "outline" else "ghost",
        onClick = function()
          view.update(function()
            state.isImporting = not state.isImporting
          end)
        end,
      }),
    }),
  }
  local items = itemsOf(view, width - tokens.SCROLL_GUTTER, actions)
  local taken = 2 * (style.CONTROL.sm + style.GAP.icon)
  taken += if state.isImporting then IMPORTER else 0
  taken += if state.isEditingEnvironment then EDITOR + style.CONTROL.sm + 2 * style.GAP.icon else 0
  taken += if state.choosing == "environment" then rows.lines(#state.book.environments + 2) else 0

  if state.isImporting then
    table.insert(children, importer(view, width, actions))
  end

  table.insert(children, rows.list("list", width, math.max(style.CONTROL.lg, height - taken), items))
  table.insert(children, kit.space())

  if state.isEditingEnvironment then
    table.insert(children, editor(view, width, actions))
  end

  local last = environments(view, width, actions)
  table.move(last, 1, #last, #children + 1, children)

  return ui.column(
    { key = "collection", width = width, height = height, gap = style.GAP.icon, align = "stretch" },
    children
  )
end

return table.freeze(M)
