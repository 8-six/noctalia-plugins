--!strict
-- A card from a query you write, SQL included, with the result beside it. The query runs only when
-- asked: a half-typed SELECT should not reach a production database.

local context = require("./context.luau")
local footer = require("./footer.luau")
local kit = require("../ui/kit.luau")
local picker = require("./picker.luau")
local preview = require("./preview.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../lib/tokens.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Panel = context.Panel
type Datasource = { uid: string, type: string?, name: string? }

type Form = {
  fields: any, -- the arguments of card.create
  datasources: { Datasource }?,
  isLoading: boolean,
  isSaving: boolean,
  hasRun: boolean,
  problems: { [string]: string },
}

local PREVIEW_SHARE = 0.46
local EDITOR_HEIGHT = 190
local PREVIEW_HEIGHT, EXPANDED_PREVIEW_HEIGHT = 240, 420
local SQL_TYPES = table.freeze({ "postgres", "mysql", "mssql", "sqlite", "clickhouse", "oracle", "snowflake" })

local M = {}

local forms: { [Panel]: Form } = setmetatable({}, { __mode = "k" }) :: any

local function formOf(self: Panel): Form
  local known = forms[self]

  if known then
    return known
  end

  local first = if self.config then self.config.connections[1] else nil
  local form: Form = {
    fields = { type = "timeseries", from = "now-24h", connection = if first then first.id else nil },
    isLoading = false,
    isSaving = false,
    hasRun = false,
    problems = {},
  }
  forms[self] = form

  return form
end

local function loadDatasources(self: Panel, form: Form)
  form.isLoading = true

  context.send(self, "browse.datasources", { connection = form.fields.connection }, function(reply)
    form.isLoading = false
    form.datasources = if reply.ok then util.asTable(reply.datasources) else {}

    if not reply.ok then
      form.problems.datasource = text.replyError(reply)
    end

    -- The list shows its first entry, so that is the one a query has to use.
    local first = if form.datasources then form.datasources[1] else nil

    if first and form.fields.datasource == nil then
      form.fields.datasource = { uid = first.uid, type = first.type }
    end
  end)
end

local function isSql(form: Form): boolean
  local kind = string.lower(tostring(util.asTable(form.fields.datasource).type))

  for _, name in SQL_TYPES do
    if string.find(kind, name, 1, true) then
      return true
    end
  end

  return false
end

local function validate(form: Form): boolean
  local problems: { [string]: string } = {}

  if form.fields.datasource == nil then
    problems.datasource = noctalia.tr("query.need_ds")
  end

  if util.trim(form.fields.query or "") == "" then
    problems.query = noctalia.tr("query.need_query")
  end

  form.problems = problems

  return next(problems) == nil
end

local function run(self: Panel, form: Form)
  if validate(form) then
    form.hasRun = true
    context.requestPreview(self, { create = util.deepCopy(form.fields) }, true)
  end

  context.invalidate(self)
end

-- After the first run, look and range changes show at once.
local function set(self: Panel, form: Form, name: string, value: any)
  form.fields[name] = value

  if form.hasRun then
    context.requestPreview(self, { create = util.deepCopy(form.fields) })
  end

  context.invalidate(self)
end

local function create(self: Panel, form: Form, onCreated: types.ReplyFn)
  if not validate(form) then
    context.invalidate(self)
    return
  end

  form.isSaving = true

  context.send(self, "card.create", form.fields, function(reply)
    form.isSaving = false

    if reply.ok then
      forms[self] = nil
      onCreated(reply)
    else
      context.sayFailure(self, reply)
    end
  end)

  context.invalidate(self)
end

local function sourceFields(self: Panel, form: Form, half: number): UiNode
  local options: { kit.Option } = {}

  local known: { Datasource } = form.datasources or {}

  for i, source in known do
    local option: kit.Option = { value = source.uid, label = source.name or source.uid }
    options[i] = option
  end

  local selected = util.asText(util.asTable(form.fields.datasource).uid)
  local placeholder = noctalia.tr(if form.isLoading then "card.loading" else "query.pick_ds")

  local datasource = kit.select("datasource", options, selected, placeholder, function(uid)
    for _, source in form.datasources or {} do
      if source.uid == uid then
        form.fields.datasource = { uid = uid, type = source.type }
      end
    end

    form.problems.datasource = nil
    context.invalidate(self)
  end)

  local connection = picker.connections(self, form.fields.connection, function(id)
    form.fields.connection, form.fields.datasource, form.datasources = id, nil, nil
    context.invalidate(self)
  end)

  return kit.columns({
    kit.field(noctalia.tr("add.connection"), connection, nil, nil, half),
    kit.field(noctalia.tr("query.datasource"), datasource, nil, form.problems.datasource, half),
  })
end

local function editor(self: Panel, form: Form, width: number): UiNode
  local isTimeseries = form.fields.type == "timeseries"
  local isSqlSource = isSql(form)
  local placeholder = noctalia.tr(
    if not isSqlSource then "query.query_ph" elseif isTimeseries then "query.sql_time_ph" else "query.sql_ph"
  )

  local input = kit.editor(
    `query{self.revision}`,
    form.fields.query,
    placeholder,
    EDITOR_HEIGHT,
    form.problems.query ~= nil,
    function(value)
      form.fields.query = value

      if form.problems.query then
        form.problems.query = nil
        context.invalidate(self)
      end
    end,
    function()
      run(self, form)
    end
  )

  local hint = if not isSqlSource
    then "query.query_hint"
    elseif isTimeseries then "query.sql_time_hint"
    else "query.sql_hint"

  return kit.field(
    if isSqlSource then "SQL" else noctalia.tr("query.query"),
    input,
    noctalia.tr(hint),
    form.problems.query,
    width
  )
end

local function lookSection(self: Panel, form: Form, width: number): UiNode
  local inner = width - 2 * style.SPACE.lg
  local half = (inner - style.SPACE.md) / 2
  local fields = form.fields

  local children = {
    kit.field(
      noctalia.tr("query.type"),
      picker.types(fields.type, function(kind)
        set(self, form, "type", kind)
      end, inner)
    ),
    kit.columns({
      kit.field(
        noctalia.tr("query.title"),
        kit.input(`title{self.revision}`, fields.title, noctalia.tr("query.title_ph"), function(value)
          fields.title = value
          context.invalidate(self)
        end),
        nil,
        nil,
        half
      ),
      kit.field(
        noctalia.tr("edit.unit"),
        kit.input(`unit{self.revision}`, fields.unit, "percent, ms, bytes", function(value)
          set(self, form, "unit", value)
        end),
        nil,
        nil,
        half
      ),
    }),
    kit.field(
      noctalia.tr("edit.range"),
      picker.ranges(fields.from, false, function(from)
        set(self, form, "from", from)
      end, inner)
    ),
  }

  if fields.type == "barchart" then
    table.insert(
      children,
      kit.toggle(noctalia.tr("edit.stacked"), fields.isStacked == true, function(isOn)
        set(self, form, "isStacked", isOn)
      end)
    )
  end

  return kit.section(noctalia.tr("edit.sec_look"), children, width)
end

function M.draw(self: Panel, onCreated: types.ReplyFn): UiNode
  local form = formOf(self)

  if form.datasources == nil and not form.isLoading and form.fields.connection then
    loadDatasources(self, form)
  end

  local width = self.width
  local previewWidth = math.floor(width * PREVIEW_SHARE)
  local formWidth = width - previewWidth - style.SPACE.lg -- the scroll bar fits between them
  local half = (formWidth - 2 * style.SPACE.lg - style.SPACE.md) / 2
  local sections = {
    kit.section(
      noctalia.tr("edit.sec_data"),
      { sourceFields(self, form, half), editor(self, form, formWidth - 2 * style.SPACE.lg) },
      formWidth
    ),
    lookSection(self, form, formWidth),
  }
  local title = util.asText(form.fields.title) or noctalia.tr("query.preview")
  local result = if form.hasRun
    then preview.draw(self, {
      title = title,
      width = previewWidth,
      height = if self.isExpanded then EXPANDED_PREVIEW_HEIGHT else PREVIEW_HEIGHT,
      look = self.look,
    })
    else kit.empty(
      "player-play",
      noctalia.tr("query.preview"),
      noctalia.tr("query.preview_hint"),
      nil,
      previewWidth
    )

  return ui.column({ key = "query", flexGrow = 1, gap = style.SPACE.md }, {
    ui.row({ flexGrow = 1, gap = 0, align = "stretch", justify = "space_between" }, {
      kit.scroll("query-form", formWidth, style.SPACE.md, sections),
      ui.column({ width = previewWidth, paddingV = tokens.SCROLL_INSET.y, align = "start" }, { result }),
    }),
    footer.draw({}, {
      kit.button("run", noctalia.tr("query.run"), "player-play", "secondary", function()
        run(self, form)
      end),
      kit.button(
        "create",
        noctalia.tr(if form.isSaving then "common.saving" else "query.create"),
        "check",
        "primary",
        function()
          create(self, form, onCreated)
        end,
        not form.isSaving
      ),
    }),
  })
end

return table.freeze(M)
