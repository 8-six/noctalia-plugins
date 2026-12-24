--!strict
-- A card from a query you write, SQL included, with the result beside it. The query runs only when
-- asked: a half-typed SELECT should not reach a production database.

local context = require("./context.luau")
local footer = require("./footer.luau")
local kit = require("../ui/kit.luau")
local picker = require("./picker.luau")
local preview = require("./preview.luau")
local sources = require("./sources.luau")
local style = require("../ui/style.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Panel = context.Panel

type Form = {
  fields: any, -- the arguments of card.create
  isSaving: boolean,
  hasRun: boolean,
  problems: { [string]: string },
}

local FORM_WIDTH = 640 -- beside the preview, in the large panel
local EDITOR_HEIGHT, WIDE_EDITOR_HEIGHT = 110, 220
local PREVIEW_HEIGHT, WIDE_PREVIEW_HEIGHT = preview.STAGE_BODY, 260
local QUARTERS = 4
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
    isSaving = false,
    hasRun = false,
    problems = {},
  }
  forms[self] = form

  return form
end

-- The list shows its first entry, so that is the one a query has to use.
local function pickFirst(self: Panel, form: Form)
  local list = sources.of(self, form.fields.connection).list
  local first = if list then list[1] else nil

  if first and form.fields.datasource == nil then
    form.fields.datasource = { uid = first.uid, type = first.type }
  end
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

-- Coming back to the form finds the chart it had.
function M.resume(self: Panel)
  sources.forget(self)
  local form = forms[self]

  if form and form.hasRun then
    context.requestPreview(self, { create = util.deepCopy(form.fields) }, true)
  end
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
  local fields = form.fields
  local known = sources.of(self, fields.connection)

  local datasource = sources.select(self, known, util.asText(util.asTable(fields.datasource).uid), function(source)
    fields.datasource = source
    form.problems.datasource = nil
  end)

  local connection = picker.connections(self, fields.connection, function(id)
    fields.connection, fields.datasource = id, nil
    context.invalidate(self)
  end)

  return kit.columns({
    kit.field(noctalia.tr("add.connection"), connection, nil, nil, half),
    kit.field(noctalia.tr("query.datasource"), datasource, nil, form.problems.datasource or known.problem, half),
  })
end

local function editor(self: Panel, form: Form, width: number, height: number): UiNode
  local isTimeseries = form.fields.type == "timeseries"
  local isSqlSource = isSql(form)
  local placeholder = noctalia.tr(
    if not isSqlSource then "query.query_ph" elseif isTimeseries then "query.sql_time_ph" else "query.sql_ph"
  )

  local input = kit.editor(
    `query{self.revision}`,
    form.fields.query,
    placeholder,
    height,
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

local function lookFields(self: Panel, form: Form, inner: number): { UiNode }
  local half, quarter = kit.part(inner, 1, 2), kit.part(inner, 1, QUARTERS)
  local fields = form.fields

  local title = kit.input(`title{self.revision}`, fields.title, noctalia.tr("query.title_ph"), function(value)
    fields.title = value
    context.invalidate(self)
  end)

  local unit = kit.input(`unit{self.revision}`, fields.unit, "ms, bytes", function(value)
    set(self, form, "unit", value)
  end)

  local range = picker.rangeSelect(fields.from, function(from)
    set(self, form, "from", from)
  end)

  local children = {
    kit.field(
      noctalia.tr("query.type"),
      picker.types(fields.type, function(kind)
        set(self, form, "type", kind)
      end, inner)
    ),
    kit.columns({
      kit.field(noctalia.tr("query.title"), title, nil, nil, half),
      kit.field(noctalia.tr("edit.unit"), unit, nil, nil, quarter),
      kit.field(noctalia.tr("edit.range"), range, nil, nil, quarter),
    }),
  }

  if fields.type == "barchart" then
    table.insert(
      children,
      kit.toggle(noctalia.tr("edit.stacked"), fields.isStacked == true, function(isOn)
        set(self, form, "isStacked", isOn)
      end)
    )
  end

  return children
end

local function drawResult(self: Panel, form: Form, width: number, isWide: boolean): UiNode
  local height = if isWide then WIDE_PREVIEW_HEIGHT else PREVIEW_HEIGHT

  if not form.hasRun then
    local title, hint = noctalia.tr("query.preview"), noctalia.tr("query.preview_hint")
    return kit.empty("chart-line", title, hint, nil, width, if isWide then nil else preview.heightOf(self.look, height))
  end

  return preview.stage(self, {
    title = util.asText(form.fields.title) or noctalia.tr("query.preview"),
    width = width,
    height = height,
    look = self.look,
  }, width, isWide)
end

local function drawForm(self: Panel, form: Form, width: number, isWide: boolean): UiNode
  local inner = kit.paneRoom(width)

  local children = {
    sourceFields(self, form, kit.part(inner, 1, 2)),
    editor(self, form, inner, if isWide then WIDE_EDITOR_HEIGHT else EDITOR_HEIGHT),
  }

  for _, node in lookFields(self, form, inner) do
    table.insert(children, node)
  end

  return kit.pane("query-form", width, style.SPACE.lg, children)
end

local function actionBar(self: Panel, form: Form, onCreated: types.ReplyFn): UiNode
  return footer.draw({}, {
    kit.button("run", noctalia.tr("query.run"), "player-play", "outline", function()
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
  })
end

function M.draw(self: Panel, onCreated: types.ReplyFn): UiNode
  local form = formOf(self)

  if form.fields.connection then
    pickFirst(self, form)
  end

  local width, gap = self.width, style.SPACE.md
  local isWide = self.isExpanded and width > 2 * FORM_WIDTH
  local formWidth = if isWide then FORM_WIDTH else width

  local parts = {
    drawResult(self, form, if isWide then width - formWidth - gap else width, isWide),
    drawForm(self, form, formWidth, isWide),
  }

  return ui.column({ key = "query", flexGrow = 1, gap = gap }, {
    if isWide
      then ui.row({ key = "wide", flexGrow = 1, gap = gap, align = "stretch" }, parts)
      else ui.column({ key = "narrow", flexGrow = 1, gap = gap, align = "stretch" }, parts),
    actionBar(self, form, onCreated),
  })
end

return table.freeze(M)
