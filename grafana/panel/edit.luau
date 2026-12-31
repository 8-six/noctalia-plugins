--!strict
-- "Edit card": your changes on top of what Grafana says, with the result beside the form.

local cardform = require("../lib/cardform.luau")
local cardlib = require("../lib/card.luau")
local context = require("./context.luau")
local footer = require("./footer.luau")
local grid = require("./grid.luau")
local interpolate = require("../lib/interpolate.luau")
local kit = require("../ui/kit.luau")
local layout = require("../lib/layout.luau")
local limits = require("../lib/limits.luau")
local looks = require("../lib/look.luau")
local picker = require("./picker.luau")
local preview = require("./preview.luau")
local query = require("../lib/query.luau")
local sources = require("./sources.luau")
local sqlguard = require("../lib/sqlguard.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Panel = context.Panel
type Card = types.Card

export type Tools = {
  delete: (id: string) -> (),
  duplicate: (card: Card) -> (),
  sync: (card: Card) -> (), -- asks Grafana now
}

type Form = {
  id: string,
  patch: any, -- the arguments of card.update
  saved: any,
  isCustomRange: boolean,
  isSaving: boolean,
  tab: string,
  shownQuery: string?, -- the query of the preview
}

local FORM_WIDTH = 640 -- beside the preview, in the large panel
local MAX_OPTIONS = 40
local EDITOR_HEIGHT = 130
local OVERRIDES = table.freeze({ "title", "type", "unit", "decimals", "min", "max", "isStacked" })
local DRAGGED: { [string]: string? } = { span = "size", height = "bodyHeight" }
local FOLLOW = "" -- a choice left to the settings
-- What each kind of chart can choose for itself.
local LOOK_FIELDS: { [string]: { string }? } = {
  timeseries = { "lineStyle", "fill", "legend", "legendValue" },
  barchart = { "legend", "legendValue" },
  piechart = { "pie" },
  gauge = { "gauge" },
}
local QUARTERS = 4
local FULL, HALF = "2", "1"

local M = {}

local forms: { [Panel]: Form } = setmetatable({}, { __mode = "k" }) :: any

local function overridesOf(card: Card): any
  local copy: { [string]: any } = {}

  for _, name in OVERRIDES do
    local value = if card.overrides then card.overrides[name] else nil
    copy[name] = if value == nil then "" else value
  end

  return copy
end

local function rangeOf(card: Card): types.Range
  local range: types.Range? = card.range or card.source.upstream.time
  return if range then { from = range.from, to = range.to } else { from = "now-6h", to = "now" }
end

local function patchOf(card: Card): any
  local vars: { [string]: { string }? } = {}

  for name, var in cardlib.effective(card).vars do
    vars[name] = table.clone(var.values)
  end

  local isQuery = card.source.kind == "query"

  return {
    overrides = overridesOf(card),
    range = rangeOf(card),
    refresh = card.refresh or "",
    sync = card.sync or "auto",
    span = card.span or 1,
    height = card.height or "md",
    size = card.size or "",
    bodyHeight = card.bodyHeight or "",
    look = table.clone(card.look or {}),
    colors = card.colors or "theme",
    warn = card.warn or "",
    connection = card.connection,
    vars = vars,
    query = if isQuery then query.textFromTarget(card.source.upstream.spec.targets[1]) else nil,
  }
end

function M.open(self: Panel, card: Card)
  local patch = patchOf(card)
  local range = patch.range
  forms[self] = {
    id = card.id,
    patch = patch,
    saved = util.deepCopy(patch),
    isCustomRange = not picker.isPreset(range.from, range.to),
    isSaving = false,
    tab = "chart",
    shownQuery = patch.query,
  }
  sources.forget(self)
  context.go(self, "edit")
  context.requestPreview(self, { id = card.id, patch = util.deepCopy(patch) }, true)
  local current = self.preview

  if current then
    current.state = self.states[card.id]
  end
end

function M.setTab(self: Panel, tab: string)
  local form = forms[self]

  if form then
    form.tab = tab
    self.revision += 1 -- the inputs of the new tab show what the form holds
    context.invalidate(self)
  end
end

function M.isDirty(self: Panel): boolean
  local form = forms[self]
  return form ~= nil and not util.deepEqual(form.patch, form.saved)
end

-- A reference, or the name of the data source in an old dashboard.
local function datasourceOf(form: Form, card: Card): any
  local spec = card.source.upstream.spec
  return form.patch.datasource or util.asTable(spec.targets[1]).datasource or spec.datasource
end

local function problemsOf(self: Panel, form: Form): cardform.Problems
  local card, overrides, range = context.findCard(self, form.id), form.patch.overrides, form.patch.range
  local spec: any = if card then card.source.upstream.spec else {}

  local problems = cardform.problems({
    decimals = overrides.decimals,
    min = overrides.min,
    max = overrides.max,
    from = range.from,
    to = range.to,
  }, spec.min, spec.max, noctalia.nowMs())
  local typed = form.patch.query

  if card and typed and sqlguard.isSql(util.asTable(datasourceOf(form, card)).type) then
    problems.query = sqlguard.problem(typed)
  end

  return problems
end

local function save(self: Panel, form: Form)
  form.isSaving = true

  context.send(self, "card.update", { id = form.id, patch = form.patch }, function(reply)
    form.isSaving = false

    if reply.ok then
      context.go(self, "grid")
      context.reveal(self, form.id)
    else
      context.sayFailure(self, reply)
    end
  end)

  context.invalidate(self)
end

local function changed(self: Panel, form: Form)
  -- The last good preview stays while a field is wrong.
  if next(problemsOf(self, form)) then
    context.invalidate(self)
    return
  end

  form.shownQuery = form.patch.query
  context.requestPreview(self, { id = form.id, patch = util.deepCopy(form.patch) })
end

local function undo(self: Panel, form: Form)
  form.patch = util.deepCopy(form.saved)
  form.isCustomRange = not picker.isPreset(form.patch.range.from, form.patch.range.to)
  self.revision += 1

  changed(self, form)
end

local function actionBar(self: Panel, form: Form, card: Card, tools: Tools): UiNode
  local isDirty = M.isDirty(self)

  return footer.draw({
    footer.deleteButton(self, function()
      context.go(self, "grid")
      tools.delete(form.id)
    end),
    kit.button("duplicate", noctalia.tr("menu.duplicate"), "copy-plus", "ghost", function()
      tools.duplicate(card)
    end, not isDirty),
  }, {
    kit.button("undo", noctalia.tr("edit.undo"), "arrow-back-up", "ghost", function()
      undo(self, form)
    end, isDirty),
    kit.button(
      "save",
      noctalia.tr(if form.isSaving then "common.saving" else "common.save"),
      "check",
      "primary",
      function()
        save(self, form)
      end,
      not form.isSaving and isDirty and next(problemsOf(self, form)) == nil
    ),
  })
end

-- A tab with something to correct says so, because Save waits for it.
local function tabsOf(self: Panel, form: Form, card: Card): { kit.Option }
  local wrong: { [string]: boolean } = {}

  for name in problemsOf(self, form) do
    wrong[if name == "from" or name == "to" or name == "query" then "data" else "chart"] = true
  end

  local tabs: { kit.Option } = {
    {
      value = "chart",
      label = noctalia.tr("edit.sec_chart"),
      glyph = if wrong.chart then "alert-circle" else "chart-line",
    },
    {
      value = "data",
      label = noctalia.tr("edit.sec_data"),
      glyph = if wrong.data then "alert-circle" else "database",
    },
    { value = "look", label = noctalia.tr("edit.sec_look"), glyph = "palette" },
  }

  if cardlib.isImport(card) and not form.patch.isDetached then
    table.insert(tabs, { value = "sync", label = noctalia.tr("edit.sec_sync"), glyph = "refresh" })
  end

  return tabs
end

local function override(self: Panel, form: Form, name: string, value: any)
  form.patch.overrides[name] = value
  changed(self, form)
end

local function setter(self: Panel, form: Form, name: string): (string) -> ()
  return function(value)
    override(self, form, name, value)
  end
end

local function numberSetter(self: Panel, form: Form, name: string): (string) -> ()
  return function(value)
    override(self, form, name, cardform.number(value))
  end
end

local function problemText(self: Panel, form: Form, name: string): string?
  local problem = problemsOf(self, form)[name]
  return if problem then noctalia.tr(`edit.problem.{problem}`) else nil
end

local function numberField(self: Panel, form: Form, name: string, fallback: number?, width: number): UiNode
  local input = kit.input(
    `{name}{self.revision}`,
    tostring(form.patch.overrides[name]),
    if fallback then tostring(fallback) else noctalia.tr("edit.auto"),
    numberSetter(self, form, name)
  )

  return kit.field(noctalia.tr(`edit.{name}`), input, nil, problemText(self, form, name), width)
end

local function kindOf(form: Form, card: Card): string
  local own = form.patch.overrides.type
  return if own ~= "" then own else card.source.upstream.spec.type
end

-- The limits come from Grafana, so a panel without them has nothing to choose.
local function warnField(self: Panel, form: Form, width: number): UiNode?
  local state = self.states[form.id]
  local model = if state then state.model else nil
  local options: { kit.Option } = { { value = "", label = noctalia.tr("edit.warn_none") } }

  if model == nil then
    return nil
  end

  for _, limit in limits.available(model.thresholds) do
    local value = text.value(limits.valueOf(model.thresholds, limit), model.unit, nil)
    table.insert(options, 2, { value = limit, label = `{noctalia.tr(`edit.warn_{limit}`)} · {value}` })
  end

  if #options == 1 then
    return nil
  end

  local control = kit.select("warn", options, form.patch.warn, "", function(value)
    form.patch.warn = value
    context.invalidate(self)
  end)

  return kit.field(noctalia.tr("edit.warn"), control, noctalia.tr("edit.warn_hint"), nil, width)
end

-- What it shows: the kind of chart and how its numbers read.
local function chartTab(self: Panel, form: Form, card: Card, inner: number): { UiNode }
  local spec = card.source.upstream.spec
  local overrides, revision = form.patch.overrides, self.revision
  local kind = kindOf(form, card)
  local half, quarter = kit.part(inner, 1, 2), kit.part(inner, 1, QUARTERS)
  local title = kit.input(`title{revision}`, overrides.title, spec.title, setter(self, form, "title"))
  local automatic = noctalia.tr("edit.auto")
  local unit = kit.input(`unit{revision}`, overrides.unit, spec.unit or automatic, setter(self, form, "unit"))
  local last = { numberField(self, form, "min", spec.min, quarter), numberField(self, form, "max", spec.max, quarter) }

  if kind == "barchart" then
    local isStacked = if overrides.isStacked ~= "" then overrides.isStacked else spec.isStacked == true

    local toggle = kit.toggle(noctalia.tr("edit.stacked"), isStacked, function(isOn)
      override(self, form, "isStacked", isOn)
    end)

    table.insert(last, kit.field(noctalia.tr("edit.columns"), toggle, nil, nil, half))
  end

  local rows = { last }
  local warning = warnField(self, form, half)

  if warning and kind == "barchart" then
    table.insert(rows, { warning })
  elseif warning then
    table.insert(last, warning)
  end

  local fields = {
    kit.field(
      noctalia.tr("edit.type"),
      picker.types(kind, function(value)
        override(self, form, "type", if value == spec.type then "" else value)
      end, inner)
    ),
    kit.columns({
      kit.field(noctalia.tr("edit.title"), title, nil, nil, half),
      kit.field(noctalia.tr("edit.unit"), unit, nil, nil, quarter),
      numberField(self, form, "decimals", spec.decimals, quarter),
    }),
  }

  for _, row in rows do
    table.insert(fields, kit.columns(row))
  end

  return fields
end

local function labels(prefix: string, values: { string }): { kit.Option }
  local options: { kit.Option } = {}

  for i, value in values do
    options[i] = { value = value, label = noctalia.tr(`{prefix}{value}`) }
  end

  return options
end

local function choice(
  self: Panel,
  form: Form,
  name: string,
  selected: string?,
  options: { kit.Option },
  width: number,
  hint: string?
): UiNode
  local control = kit.choice(name, options, selected, function(value)
    form.patch[name] = tonumber(value) or value

    -- A size picked here replaces the one that was dragged.
    if DRAGGED[name] then
      form.patch[DRAGGED[name]] = ""
    end

    changed(self, form)
  end, width)

  return kit.field(noctalia.tr(`edit.{name}`), control, hint, nil, width)
end

-- The size on the panel. One that was dragged is none of these.
local function sizeFields(self: Panel, form: Form, width: number): { UiNode }
  local patch = form.patch
  local span = if patch.size ~= "" then nil elseif patch.span >= 2 then FULL else HALF
  local height = if patch.bodyHeight ~= "" then nil else patch.height
  local dragged = noctalia.tr("edit.dragged")

  return {
    choice(self, form, "span", span, labels("edit.span", { HALF, FULL }), width, if span then nil else dragged),
    choice(self, form, "height", height, labels("edit.", { "sm", "md", "lg" }), width, if height then nil else dragged),
  }
end

local function lookChoice(self: Panel, form: Form, field: string, width: number): UiNode
  local key = looks.key(field)
  local inherited = noctalia.tr(`settings.{key}.options.{(self.look :: any)[field]}`)
  local options: { kit.Option } = {
    { value = FOLLOW, label = noctalia.tr("edit.look_follow", { value = inherited }) },
  }

  for _, value in looks.options(field) do
    table.insert(options, { value = value, label = noctalia.tr(`settings.{key}.options.{value}`) })
  end

  local current = form.patch.look[field] or FOLLOW

  local control = kit.select(`look:{field}`, options, current, "", function(value)
    -- A new table, because drawings are kept by the one they used.
    local look = table.clone(form.patch.look)
    look[field] = if value ~= FOLLOW then value else nil
    form.patch.look = look
    changed(self, form)
  end)

  return kit.field(noctalia.tr(`settings.{key}.label`), control, nil, nil, width)
end

-- How it looks: its size, and where it differs from the settings of the plugin.
local function lookTab(self: Panel, form: Form, card: Card, inner: number): { UiNode }
  local half = kit.part(inner, 1, 2)
  local fields = sizeFields(self, form, half)
  local colors = labels("edit.colors_", { "theme", "grafana" })
  table.insert(fields, choice(self, form, "colors", form.patch.colors, colors, half))

  for _, field in LOOK_FIELDS[kindOf(form, card)] or {} do
    table.insert(fields, lookChoice(self, form, field, half))
  end

  local rows: { UiNode } = {}

  for first = 1, #fields, 2 do
    table.insert(rows, kit.columns({ fields[first], fields[first + 1] }))
  end

  return rows
end

local function toggled(values: { string }, var: types.Var, option: string): { string }
  if option == interpolate.ALL or not var.multi then
    return { option }
  end

  local result: { string } = {}
  local wasOn = false

  for _, value in values do
    if value == option then
      wasOn = true
    elseif value ~= interpolate.ALL then
      table.insert(result, value)
    end
  end

  if not wasOn then
    table.insert(result, option)
  end

  return if #result == 0 and var.includeAll then { interpolate.ALL } else result
end

local function typedValues(value: string, var: types.Var): { string }
  local values: { string } = {}

  for _, part in if var.multi then util.split(value, ",") else { value } do
    local item = util.trim(part)

    if item ~= "" then
      table.insert(values, item)
    end
  end

  return if #values == 0 and var.includeAll then { interpolate.ALL } else values
end

local function variableField(self: Panel, form: Form, var: types.Var, known: { string }?, inner: number): UiNode
  local name = var.name
  local label = var.label or name
  local current: { string } = form.patch.vars[name] or {}
  local list = if var.options and #var.options > 0 then var.options else known or {}

  if #list == 0 then
    local typed = if current[1] == interpolate.ALL then "" else table.concat(current, ", ")

    local input = kit.input(
      `var:{name}{self.revision}`,
      typed,
      if var.includeAll then noctalia.tr("edit.all") else "",
      function(value)
        form.patch.vars[name] = typedValues(value, var)
        changed(self, form)
      end
    )

    return kit.field(label, input, if var.multi then noctalia.tr("edit.var_free") else nil, nil, inner)
  end

  local options: { kit.Option } = {}

  if var.includeAll then
    table.insert(options, { value = interpolate.ALL, label = noctalia.tr("edit.all") })
  end

  for i = 1, math.min(#list, MAX_OPTIONS) do
    table.insert(options, { value = list[i], label = util.shorten(list[i], 28) })
  end

  return kit.field(
    label,
    kit.choices(`var:{name}`, options, function(value)
      return table.find(current, value) ~= nil
    end, function(value)
      form.patch.vars[name] = toggled(current, var, value)
      changed(self, form)
    end, inner)
  )
end

local function rangeFields(self: Panel, form: Form, half: number): { UiNode }
  local range = form.patch.range

  local nodes = {
    kit.field(
      noctalia.tr("edit.range"),
      picker.ranges(if form.isCustomRange then picker.CUSTOM else range.from, function(value)
        form.isCustomRange = value == picker.CUSTOM

        if not form.isCustomRange then
          range.from, range.to = value, "now"
        end

        changed(self, form)
      end, 2 * half + style.SPACE.md)
    ),
  }

  if form.isCustomRange then
    local function edge(name: string): UiNode
      return kit.field(
        noctalia.tr(`edit.{name}`),
        kit.input(`{name}{self.revision}`, range[name], "now-6h", function(value)
          range[name] = value
          changed(self, form)
        end),
        nil,
        problemText(self, form, name),
        half
      )
    end

    table.insert(nodes, kit.columns({ edge("from"), edge("to") }))
  end

  return nodes
end

local function visibleVariables(card: Card): { types.Var }
  local list: { types.Var } = {}

  for _, var in card.source.upstream.vars do
    if var.type ~= "constant" and var.type ~= "adhoc" then
      table.insert(list, var)
    end
  end

  return list
end

local function queryField(self: Panel, form: Form, width: number): UiNode
  local isStale = form.patch.query ~= form.shownQuery
  local problem = problemsOf(self, form).query

  local function run()
    changed(self, form)
  end

  local input = kit.editor(`query{self.revision}`, form.patch.query, "", EDITOR_HEIGHT, problem ~= nil, function(value)
    form.patch.query = value
    context.invalidate(self)
  end, run)

  local hint = noctalia.tr(if isStale then "query.stale" else "query.submit_hint")

  return ui.column({ key = "query", width = width, gap = style.SPACE.sm, align = "stretch" }, {
    kit.field(noctalia.tr("query.query"), input, nil, if problem then text.errorTitle(problem) else nil, width),
    ui.row({ key = "run", gap = style.SPACE.sm, align = "center" }, {
      kit.caption(hint, if isStale then "tertiary" else nil),
      ui.spacer({ flexGrow = 1 }),
      kit.button("run", noctalia.tr("query.run"), "player-play", "outline", run, isStale and problem == nil),
    }),
  })
end

local function datasourceField(self: Panel, form: Form, card: Card, width: number): UiNode
  local known = sources.of(self, form.patch.connection)
  local current = sources.find(known, datasourceOf(form, card))

  local control = sources.select(self, known, current, function(source)
    form.patch.datasource = source
    changed(self, form)
  end)

  return kit.field(noctalia.tr("query.datasource"), control, nil, known.problem, width)
end

local function dataTab(self: Panel, form: Form, card: Card, inner: number): { UiNode }
  local half = kit.part(inner, 1, 2)
  local patch = form.patch
  local state = self.states[card.id]
  local children: { UiNode } = {}

  if patch.query then
    table.insert(children, datasourceField(self, form, card, inner))
    table.insert(children, queryField(self, form, inner))
  end

  for _, node in rangeFields(self, form, half) do
    table.insert(children, node)
  end

  for _, var in visibleVariables(card) do
    local known = if state and state.varOptions then state.varOptions[var.name] else nil
    table.insert(children, variableField(self, form, var, known, inner))
  end

  local refresh = kit.input(
    `refresh{self.revision}`,
    patch.refresh,
    card.source.upstream.refresh or "5m",
    function(value)
      patch.refresh = value
      context.invalidate(self)
    end
  )

  table.insert(
    children,
    kit.columns({
      kit.field(
        noctalia.tr("edit.connection"),
        picker.connections(self, patch.connection, function(id)
          patch.connection = id
          changed(self, form)
        end),
        nil,
        nil,
        half
      ),
      kit.field(noctalia.tr("edit.refresh"), refresh, nil, nil, half),
    })
  )

  return children
end

-- The card stays Grafana's until it is saved, so "Undo changes" takes this back too.
local function detach(self: Panel, form: Form, card: Card)
  local patch = form.patch
  patch.isDetached, patch.sync = true, "off"
  patch.query = query.textFromTarget(card.source.upstream.spec.targets[1])
  form.tab = "data"
  self.revision += 1
  changed(self, form)
end

local function syncTab(self: Panel, form: Form, card: Card, inner: number, tools: Tools): { UiNode }
  local mode, source = form.patch.sync, card.source
  local origin = { dash = source.dashboardTitle or "", panel = tostring(source.panelId or "") }

  return {
    kit.caption(noctalia.tr("edit.origin_import", origin), nil, inner),
    choice(
      self,
      form,
      "sync",
      mode,
      labels("sync.mode_", { "auto", "warn", "off" }),
      kit.part(inner, 2, 3),
      noctalia.tr(`sync.hint.{mode}`)
    ),
    ui.row({ key = "now" }, {
      kit.button("sync", noctalia.tr("menu.sync"), "cloud-download", "outline", function()
        tools.sync(card)
      end, not M.isDirty(self)),
    }),
    kit.field(
      noctalia.tr("edit.detach_title"),
      ui.row({ gap = style.SPACE.sm }, {
        kit.button("detach", noctalia.tr("edit.detach"), "code", "outline", function()
          detach(self, form, card)
        end),
      }),
      noctalia.tr("edit.detach_hint"),
      nil,
      inner
    ),
  }
end

local TABS: { [string]: ((self: Panel, form: Form, card: Card, inner: number, tools: Tools) -> { UiNode })? } = {
  chart = chartTab,
  data = dataTab,
  look = lookTab,
  sync = syncTab,
}

local function drawForm(self: Panel, form: Form, card: Card, width: number, tools: Tools): UiNode
  local content = (TABS[form.tab] or chartTab)(self, form, card, kit.paneRoom(width), tools)

  return ui.column({ key = "form", width = width, flexGrow = 1, gap = style.SPACE.sm, align = "stretch" }, {
    kit.tabs("tab", tabsOf(self, form, card), form.tab, function(tab)
      M.setTab(self, tab)
    end, width),
    kit.pane(`edit:{form.tab}`, width, style.SPACE.lg, content),
  })
end

local function drawPreview(self: Panel, form: Form, card: Card, width: number, isWide: boolean): UiNode
  local patch = form.patch
  local look = looks.forCard(self.look, patch.look)
  local size = if patch.size ~= "" then patch.size else nil
  local draft: any = { span = patch.span, size = size, height = patch.height, bodyHeight = tonumber(patch.bodyHeight) }

  local options: layout.Options = {
    columns = grid.columns(self),
    isWide = self.isExpanded,
    rowHeight = layout.ROW_HEIGHT,
  }

  local room = if isWide then width - 2 * preview.STAGE_PADDING else width
  local step = (room + style.CARD_GAP) / layout.UNITS

  return preview.stage(self, {
    title = util.asText(patch.overrides.title) or cardlib.title(card),
    width = step * layout.widthOf(draft, options) - style.CARD_GAP,
    height = layout.body(draft, options),
    look = look,
  }, width, isWide)
end

function M.draw(self: Panel, tools: Tools): UiNode
  local form = forms[self]
  local card = if form then context.findCard(self, form.id) else nil

  if card == nil then
    context.go(self, "grid")
    return ui.spacer({ flexGrow = 1 })
  end

  local width, gap = self.width, style.SPACE.md
  local isWide = self.isExpanded and width > 2 * FORM_WIDTH
  local formWidth = if isWide then FORM_WIDTH else width

  local parts = {
    drawPreview(self, form, card, if isWide then width - formWidth - gap else width, isWide),
    drawForm(self, form, card, formWidth, tools),
  }

  return ui.column({ flexGrow = 1, gap = gap }, {
    kit.panes(isWide, parts),
    footer.question(self, "grid") or actionBar(self, form, card, tools),
  })
end

return table.freeze(M)
