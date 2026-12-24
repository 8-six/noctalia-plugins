--!strict
-- "Edit card": your changes on top of what Grafana says, with the result beside the form.

local cardlib = require("../lib/card.luau")
local context = require("./context.luau")
local footer = require("./footer.luau")
local kit = require("../ui/kit.luau")
local looks = require("../lib/look.luau")
local picker = require("./picker.luau")
local preview = require("./preview.luau")
local query = require("../lib/query.luau")
local style = require("../ui/style.luau")
local tokens = require("../lib/tokens.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Panel = context.Panel
type Card = types.Card

type Form = {
  id: string,
  patch: any, -- the arguments of card.update
  saved: any,
  isCustomRange: boolean,
  isSaving: boolean,
}

local PREVIEW_SHARE = 0.44
local HEIGHTS: { [string]: number } = { sm = 110, md = 190, lg = 300 }
local MAX_OPTIONS = 40
local EDITOR_HEIGHT = 150
local OVERRIDES = table.freeze({ "title", "type", "unit", "decimals", "min", "max", "isStacked" })
local ALL = "$__all"
local DRAGGED: { [string]: string } = { span = "size", height = "bodyHeight" }
local FOLLOW = "" -- a choice left to the settings
-- What each kind of chart can choose for itself.
local LOOK_FIELDS: { [string]: { string } } = {
  timeseries = { "lineStyle", "fill", "legend", "legendValue" },
  barchart = { "legend", "legendValue" },
  piechart = { "pie" },
  gauge = { "gauge" },
}
local LOOK_COLUMNS = 2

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
  local vars: { [string]: { string } } = {}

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
  }
  context.go(self, "edit")
  context.requestPreview(self, { id = card.id, patch = util.deepCopy(patch) }, true)
  local current = self.preview

  if current then
    current.state = self.states[card.id]
  end
end

function M.isDirty(self: Panel): boolean
  local form = forms[self]
  return form ~= nil and not util.deepEqual(form.patch, form.saved)
end

local function changed(self: Panel, form: Form)
  context.requestPreview(self, { id = form.id, patch = util.deepCopy(form.patch) })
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
    override(self, form, name, tonumber((string.gsub(value, ",", "."))) or "")
  end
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

-- ── Sections ────────────────────────────────────────────────────────────────

local function numberFields(self: Panel, form: Form, spec: types.Spec, inner: number): UiNode
  local gap = style.SPACE.md
  local small = (inner - 3 * gap) / 5
  local overrides, revision = form.patch.overrides, self.revision
  local automatic = noctalia.tr("edit.auto")

  local function numeric(name: string, fallback: number?): UiNode
    local input = kit.input(
      `{name}{revision}`,
      tostring(overrides[name]),
      if fallback then tostring(fallback) else automatic,
      numberSetter(self, form, name)
    )
    return kit.field(noctalia.tr(`edit.{name}`), input, nil, nil, small)
  end

  local unit = kit.input(`unit{revision}`, overrides.unit, spec.unit or automatic, setter(self, form, "unit"))

  return kit.columns({
    kit.field(noctalia.tr("edit.unit"), unit, nil, nil, small * 2),
    numeric("decimals", spec.decimals),
    numeric("min", spec.min),
    numeric("max", spec.max),
  })
end

local function choice(
  self: Panel,
  form: Form,
  name: string,
  labels: { [string]: string },
  values: { string },
  width: number
): UiNode
  local options: { kit.Option } = {}

  for i, value in values do
    options[i] = { value = value, label = noctalia.tr(labels[value]) }
  end

  return kit.choice(name, options, tostring(form.patch[name]), function(value)
    form.patch[name] = tonumber(value) or value

    -- A size picked here replaces the one that was dragged.
    if DRAGGED[name] then
      form.patch[DRAGGED[name]] = ""
    end

    changed(self, form)
  end, width)
end

local function shapeFields(self: Panel, form: Form, spec: types.Spec, kind: string, inner: number): { UiNode }
  local children: { UiNode } = {}
  local overrides = form.patch.overrides
  local half = (inner - style.SPACE.md) / 2

  if kind == "barchart" then
    local isStacked = if overrides.isStacked ~= "" then overrides.isStacked else spec.isStacked == true

    table.insert(
      children,
      kit.toggle(noctalia.tr("edit.stacked"), isStacked, function(isOn)
        override(self, form, "isStacked", isOn)
      end)
    )
  end

  table.insert(
    children,
    kit.columns({
      kit.field(
        noctalia.tr("edit.span"),
        choice(self, form, "span", { ["1"] = "edit.span1", ["2"] = "edit.span2" }, { "1", "2" }, half),
        nil,
        nil,
        half
      ),
      kit.field(
        noctalia.tr("edit.colors"),
        choice(
          self,
          form,
          "colors",
          { theme = "edit.colors_theme", grafana = "edit.colors_grafana" },
          { "theme", "grafana" },
          half
        ),
        nil,
        nil,
        half
      ),
    })
  )

  return children
end

local function lookChoice(self: Panel, form: Form, field: string, width: number): UiNode
  local options: { kit.Option } = { { value = FOLLOW, label = noctalia.tr("edit.look_follow") } }
  local key = looks.key(field)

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

-- How this chart differs from the settings of the plugin.
local function lookFields(self: Panel, form: Form, kind: string, inner: number): { UiNode }
  local fields = LOOK_FIELDS[kind] or {}
  local width = (inner - (LOOK_COLUMNS - 1) * style.SPACE.md) / LOOK_COLUMNS
  local rows: { UiNode } = {}

  for first = 1, #fields, LOOK_COLUMNS do
    local row: { UiNode } = {}

    for i = first, math.min(first + LOOK_COLUMNS - 1, #fields) do
      table.insert(row, lookChoice(self, form, fields[i], width))
    end

    table.insert(rows, kit.columns(row))
  end

  return rows
end

local function lookSection(self: Panel, form: Form, card: Card, width: number): UiNode
  local spec = card.source.upstream.spec
  local inner = width - 2 * style.SPACE.lg
  local overrides = form.patch.overrides
  local kind = if overrides.type ~= "" then overrides.type else spec.type

  local children = {
    kit.field(
      noctalia.tr("edit.title"),
      kit.input(`title{self.revision}`, overrides.title, spec.title, setter(self, form, "title"))
    ),
    kit.field(
      noctalia.tr("edit.type"),
      picker.types(kind, function(value)
        override(self, form, "type", if value == spec.type then "" else value)
      end, inner)
    ),
    numberFields(self, form, spec, inner),
  }

  for _, node in shapeFields(self, form, spec, kind, inner) do
    table.insert(children, node)
  end

  for _, node in lookFields(self, form, kind, inner) do
    table.insert(children, node)
  end

  local sizes = { sm = "edit.sm", md = "edit.md", lg = "edit.lg" }
  local heights = choice(self, form, "height", sizes, { "sm", "md", "lg" }, inner)
  table.insert(children, kit.field(noctalia.tr("edit.height"), heights))

  return kit.section(noctalia.tr("edit.sec_look"), children, width)
end

local function toggled(values: { string }, var: types.Var, option: string): { string }
  if option == ALL or not var.multi then
    return { option }
  end

  local result: { string } = {}
  local wasOn = false

  for _, value in values do
    if value == option then
      wasOn = true
    elseif value ~= ALL then
      table.insert(result, value)
    end
  end

  if not wasOn then
    table.insert(result, option)
  end

  return if #result == 0 and var.includeAll then { ALL } else result
end

local function typedValues(value: string, var: types.Var): { string }
  local values: { string } = {}

  for _, part in if var.multi then util.split(value, ",") else { value } do
    local item = util.trim(part)

    if item ~= "" then
      table.insert(values, item)
    end
  end

  return if #values == 0 and var.includeAll then { ALL } else values
end

local function variableField(self: Panel, form: Form, var: types.Var, known: { string }?, inner: number): UiNode
  local name = var.name
  local label = var.label or name
  local current: { string } = form.patch.vars[name] or {}
  local list = if var.options and #var.options > 0 then var.options else known or {}

  if #list == 0 then
    local typed = if current[1] == ALL then "" else table.concat(current, ", ")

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
    table.insert(options, { value = ALL, label = noctalia.tr("edit.all") })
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
      picker.ranges(if form.isCustomRange then picker.CUSTOM else range.from, true, function(value)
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
        nil,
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
  local input = kit.editor(`query{self.revision}`, form.patch.query, "", EDITOR_HEIGHT, false, function(value)
    form.patch.query = value
    context.invalidate(self)
  end, function()
    changed(self, form)
  end)

  return kit.field(noctalia.tr("query.query"), input, noctalia.tr("query.submit_hint"), nil, width)
end

local function dataSection(self: Panel, form: Form, card: Card, width: number): UiNode
  local inner = width - 2 * style.SPACE.lg
  local half = (inner - style.SPACE.md) / 2
  local patch = form.patch
  local state = self.states[card.id]
  local children: { UiNode } = {}

  if patch.query then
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

  return kit.section(noctalia.tr("edit.sec_data"), children, width)
end

local function detach(self: Panel, form: Form)
  context.send(self, "card.detach", { id = form.id }, function(reply)
    if not reply.ok then
      context.sayFailure(self, reply)
      return
    end

    local card = context.findCard(self, form.id)

    if card then
      local copy = util.deepCopy(card)
      copy.source.kind, copy.sync = "query", "off"
      M.open(self, copy)
    end
  end)
end

local function syncSection(self: Panel, form: Form, card: Card, width: number): UiNode
  local mode = form.patch.sync
  local source = card.source
  local origin = { dash = source.dashboardTitle or "", panel = tostring(source.panelId or "") }

  return kit.section(noctalia.tr("edit.sync"), {
    kit.caption(noctalia.tr("edit.origin_import", origin), nil, width - 2 * style.SPACE.lg),
    kit.field(
      noctalia.tr("edit.sync_mode"),
      choice(
        self,
        form,
        "sync",
        { auto = "sync.mode_auto", warn = "sync.mode_warn", off = "sync.mode_off" },
        { "auto", "warn", "off" },
        width - 2 * style.SPACE.lg
      ),
      noctalia.tr(`sync.hint.{mode}`),
      nil,
      width - 2 * style.SPACE.lg
    ),
    ui.row({ gap = style.SPACE.sm }, {
      kit.button("detach", noctalia.tr("edit.detach"), "code", "outline", function()
        detach(self, form)
      end),
    }),
  }, width)
end

local function actionBar(self: Panel, form: Form, onDelete: (id: string) -> ()): UiNode
  return footer.draw({
    footer.deleteButton(self, function()
      context.go(self, "grid")
      onDelete(form.id)
    end),
  }, {
    kit.button(
      "save",
      noctalia.tr(if form.isSaving then "common.saving" else "common.save"),
      "check",
      "primary",
      function()
        save(self, form)
      end,
      not form.isSaving and M.isDirty(self)
    ),
  })
end

function M.draw(self: Panel, onDelete: (id: string) -> ()): UiNode
  local form = forms[self]
  local card = if form then context.findCard(self, form.id) else nil

  if card == nil then
    context.go(self, "grid")
    return ui.spacer({ flexGrow = 1 })
  end

  local width = self.width
  local previewWidth = math.floor(width * PREVIEW_SHARE)
  local formWidth = width - previewWidth - style.SPACE.lg -- the scroll bar fits between them
  local sections = { lookSection(self, form, card, formWidth), dataSection(self, form, card, formWidth) }

  if cardlib.isImport(card) then
    table.insert(sections, syncSection(self, form, card, formWidth))
  end

  local title = util.asText(form.patch.overrides.title) or cardlib.title(card)

  local bar = footer.question(self, "grid") or actionBar(self, form, onDelete)

  return ui.column({ flexGrow = 1, gap = style.SPACE.md }, {
    ui.row({ flexGrow = 1, gap = 0, align = "stretch", justify = "space_between" }, {
      kit.scroll("edit-form", formWidth, style.SPACE.md, sections),
      ui.column({ width = previewWidth, paddingV = tokens.SCROLL_INSET.y, align = "start" }, {
        preview.draw(self, {
          title = title,
          width = previewWidth,
          height = HEIGHTS[form.patch.height] or HEIGHTS.md,
          look = looks.forCard(self.look, form.patch.look),
        }),
      }),
    }),
    bar,
  })
end

return table.freeze(M)
