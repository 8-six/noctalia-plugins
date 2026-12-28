--!strict
-- The list of connections, and the form for one of them.

local context = require("./context.luau")
local footer = require("./footer.luau")
local kit = require("../ui/kit.luau")
local lit = require("../shared/lit.luau")
local palette = require("../ui/palette.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Panel = context.Panel
type Connection = types.Connection

type Form = {
  fields: any, -- the connection being edited, plus `password`
  saved: any, -- what it was when the form opened
  problems: { [string]: string? },
  test: types.Reply?,
  isTesting: boolean,
  isSaving: boolean,
  returnTo: string,
}

local BADGE = style.CONTROL.md
local ROW_HEIGHT = BADGE + 2 * style.SPACE.lg

local M = {}

local forms: { [Panel]: Form } = setmetatable({}, { __mode = "k" }) :: any

local function connectionRow(self: Panel, connection: Connection, width: number): UiNode
  local stopped = connection.authStopped
  local detail = if stopped then noctalia.tr("conn.stopped") else noctalia.trp("conn.used_by", connection.usedBy or 0)
  local color = if stopped then "error" else "primary"

  local node = ui.row({
    key = connection.id,
    width = width,
    height = style.text(ROW_HEIGHT),
    gap = style.SPACE.md,
    paddingH = style.SPACE.lg,
    align = "center",
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
    onClick = function()
      M.edit(self, connection, "connections")
    end,
  }, {
    ui.row({
      width = BADGE,
      height = BADGE,
      radius = style.round(BADGE),
      fill = palette.alpha(color, 0.14),
      align = "center",
      justify = "center",
    }, {
      ui.glyph({ name = if stopped then "lock" else "plug-connected", size = style.GLYPH.lg, color = color }),
    }),
    ui.column({ flexGrow = 1, gap = style.SPACE.xs / 2 }, {
      ui.label({
        text = connection.name,
        fontSize = style.TYPE.body,
        fontWeight = "semibold",
        maxLines = 1,
      }),
      ui.label({
        text = connection.url,
        fontSize = style.TYPE.mini,
        color = "on_surface_variant",
        maxLines = 1,
      }),
    }),
    ui.label({
      text = detail,
      fontSize = style.TYPE.caption,
      color = if stopped then "error" else "on_surface_variant",
    }),
    ui.glyph({ name = "chevron-right", color = "on_surface_variant" }),
  })

  return lit.on(connection.id, node, style.cardLit())
end

-- As wide as what scrolls above it.
local function narrow(node: UiNode, width: number): UiNode
  return ui.column({ key = "narrow", width = width, align = "stretch" }, { node })
end

function M.drawList(self: Panel): UiNode
  local width = kit.scrollRoom(self.width)
  local rows: { UiNode } = {}

  for _, connection in if self.config then self.config.connections else {} do
    table.insert(rows, connectionRow(self, connection, width))
  end

  if #rows == 0 then
    table.insert(
      rows,
      kit.empty("plug-connected", noctalia.tr("conn.none"), noctalia.tr("conn.groups_hint"), nil, width)
    )
  end

  local add = kit.button("new", noctalia.tr("conn.new"), "plus", "primary", function()
    M.edit(self, nil, "connections")
  end)

  return ui.column({ flexGrow = 1, gap = style.SPACE.md }, {
    kit.scroll("connections", width, style.SPACE.sm, rows),
    narrow(footer.draw({ kit.caption(noctalia.tr("conn.groups_hint")) }, { add }), width),
  })
end

function M.edit(self: Panel, connection: Connection?, returnTo: string, url: string?)
  local fields: any = util.deepCopy(connection)
    or {
      auth = "basic",
      url = url,
      secretStore = if self.config then self.config.defaultBackend else "keyring",
    }
  fields.authStopped, fields.usedBy = nil, nil
  forms[self] = {
    fields = fields,
    saved = util.deepCopy(fields),
    problems = {},
    isTesting = false,
    isSaving = false,
    returnTo = returnTo,
  }
  context.go(self, "connection")
end

function M.isDirty(self: Panel): boolean
  local form = forms[self]
  return form ~= nil and not util.deepEqual(form.fields, form.saved)
end

local function formOf(self: Panel): Form
  local form = forms[self]

  if form then
    return form
  end

  M.edit(self, nil, "grid")

  return forms[self]
end

function M.returnTo(self: Panel): string
  return formOf(self).returnTo
end

function M.title(self: Panel): string
  local form = formOf(self)
  return if form.fields.id then form.saved.name or noctalia.tr("conn.edit") else noctalia.tr("conn.new")
end

local function validate(form: Form): boolean
  local fields, problems = form.fields, {} :: { [string]: string? }

  if not string.match(util.trim(fields.url or ""), "^https?://[^/%s]+") then
    problems.url = noctalia.tr("conn.need_url")
  end

  if fields.auth == "basic" and util.trim(fields.username or "") == "" then
    problems.username = noctalia.tr("conn.need_username")
  end

  local isTyped = fields.auth ~= "none" and fields.secretStore ~= "external"

  if isTyped and fields.id == nil and (fields.password or "") == "" then
    problems.password = noctalia.tr("conn.need_password")
  end

  form.problems = problems

  return next(problems) == nil
end

local function test(self: Panel, form: Form)
  if not validate(form) then
    context.invalidate(self)
    return
  end

  form.isTesting, form.test = true, nil

  context.send(self, "conn.test", form.fields, function(reply)
    form.isTesting, form.test = false, reply
  end)

  context.invalidate(self)
end

local function save(self: Panel, form: Form)
  if not validate(form) then
    context.invalidate(self)
    return
  end

  form.isSaving = true

  context.send(self, "conn.save", form.fields, function(reply)
    form.isSaving = false

    if not reply.ok then
      context.sayFailure(self, reply)
      return
    end

    context.go(self, form.returnTo)
    context.say(self, noctalia.tr("conn.saved"))
  end)

  context.invalidate(self)
end

-- Which of the two steps failed tells a wrong address from a wrong password.
local function testResult(form: Form, width: number): UiNode?
  local result = form.test

  if form.isTesting then
    return kit.banner("test", noctalia.tr("conn.testing"), "loader-2", "primary", width)
  end

  if result == nil then
    return nil
  end

  if result.ok then
    local values = { login = tostring(result.login or "-"), version = tostring(result.version or "?") }
    return kit.banner("test", noctalia.tr("conn.test_ok", values), "circle-check", "primary", width)
  end

  -- A whole sentence for each step: languages join "in the login" differently.
  local where = text.optional(`conn.failed.{result.step}`) or noctalia.tr("conn.failed.other")
  local reason = text.errorTitle(result.error, result.status)

  return kit.banner("test", `{where} {reason}`, "alert-triangle", "error", width)
end

local function setter(self: Panel, form: Form, name: string): (string) -> ()
  return function(value)
    form.fields[name] = if value ~= "" then value else nil
    form.test = nil

    -- Typing answers the complaint; saving checks again.
    if form.problems[name] then
      form.problems[name] = nil
      context.invalidate(self)
    end
  end
end

-- Enter in any field tests what was typed.
local function submit(self: Panel, form: Form): (string) -> ()
  return function()
    test(self, form)
  end
end

local function serverSection(self: Panel, form: Form, width: number): UiNode
  local fields, problems, revision = form.fields, form.problems, self.revision
  local half = kit.part(width - 2 * style.SPACE.lg, 1, 2)
  local url = kit.input(
    `url{revision}`,
    fields.url,
    "https://grafana.example.com",
    setter(self, form, "url"),
    { focus = fields.id == nil, onSubmit = submit(self, form) }
  )
  local name = kit.input(
    `name{revision}`,
    fields.name,
    noctalia.tr("conn.name_ph"),
    setter(self, form, "name"),
    { onSubmit = submit(self, form) }
  )

  return kit.section(noctalia.tr("conn.sec_server"), {
    kit.columns({
      kit.field(noctalia.tr("conn.url"), url, noctalia.tr("conn.url_hint"), problems.url, half),
      kit.field(noctalia.tr("conn.name"), name, noctalia.tr("conn.name_hint"), nil, half),
    }),
  }, width)
end

local function options(prefix: string, values: { string }): { kit.Option }
  local list: { kit.Option } = {}

  for i, value in values do
    list[i] = { value = value, label = noctalia.tr(`{prefix}.{value}`) }
  end

  return list
end

local function chooser(self: Panel, form: Form, name: string, prefix: string, values: { string }): UiNode
  return kit.choice(name, options(prefix, values), form.fields[name], function(value)
    form.fields[name] = value
    form.problems, form.test = {}, nil
    context.invalidate(self)
  end, kit.scrollRoom(self.width) - 2 * style.SPACE.lg)
end

local function loginFields(self: Panel, form: Form, half: number): { UiNode }
  local fields, problems, revision = form.fields, form.problems, self.revision
  local nodes: { UiNode } = {}

  if fields.auth == "basic" then
    local username = kit.input(
      `user{revision}`,
      fields.username,
      "admin",
      setter(self, form, "username"),
      { onSubmit = submit(self, form) }
    )
    table.insert(nodes, kit.field(noctalia.tr("conn.username"), username, nil, problems.username, half))
  end

  if fields.secretStore == "external" then
    local file = kit.input(`file{revision}`, fields.secretFile, "~/.secrets/grafana", setter(self, form, "secretFile"))
    table.insert(nodes, kit.field(noctalia.tr("conn.secret_file"), file, nil, nil, half))
  else
    local placeholder = if fields.id then noctalia.tr("conn.unchanged") else ""

    local password = kit.input(`password{revision}`, "", placeholder, setter(self, form, "password"), {
      password = true,
      onSubmit = submit(self, form),
    })

    local label = noctalia.tr(if fields.auth == "token" then "conn.token" else "conn.password")
    table.insert(nodes, kit.field(label, password, nil, problems.password, half))
  end

  return nodes
end

local function loginSection(self: Panel, form: Form, width: number): UiNode
  local fields = form.fields
  local half = kit.part(width - 2 * style.SPACE.lg, 1, 2)
  local children = { chooser(self, form, "auth", "auth", { "basic", "token", "none" }) }

  if fields.auth ~= "none" then
    table.insert(children, kit.columns(loginFields(self, form, half)))
    local store = chooser(self, form, "secretStore", "store", { "keyring", "file", "external" })
    table.insert(
      children,
      kit.field(
        noctalia.tr("conn.store"),
        store,
        noctalia.tr(`store.hint.{fields.secretStore or "keyring"}`),
        nil,
        width - 2 * style.SPACE.lg
      )
    )
  end

  return kit.section(noctalia.tr("conn.auth"), children, width)
end

local function advancedSection(self: Panel, form: Form, width: number): UiNode
  local org = kit.input(
    `org{self.revision}`,
    if form.fields.orgId then tostring(form.fields.orgId) else "",
    "1",
    function(value)
      form.fields.orgId = tonumber(value)
    end
  )

  return kit.section(noctalia.tr("conn.advanced"), {
    kit.columns({
      kit.field(
        noctalia.tr("conn.org"),
        org,
        noctalia.tr("conn.org_hint"),
        nil,
        kit.part(width - 2 * style.SPACE.lg, 1, 2)
      ),
    }),
    kit.toggle(noctalia.tr("conn.insecure"), form.fields.insecureTls == true, function(isOn)
      form.fields.insecureTls = isOn
      context.invalidate(self)
    end),
  }, width)
end

local function remove(self: Panel, form: Form)
  context.send(self, "conn.delete", { id = form.fields.id }, function(reply)
    if reply.ok then
      context.go(self, "connections")
      context.say(self, noctalia.tr("conn.deleted"))
    elseif reply.error == "in_use" then
      context.say(self, noctalia.trp("conn.in_use", reply.count), true)
    else
      context.sayFailure(self, reply)
    end
  end)
end

function M.drawForm(self: Panel): UiNode
  local form = formOf(self)
  local width = kit.scrollRoom(self.width)
  local sections =
    { serverSection(self, form, width), loginSection(self, form, width), advancedSection(self, form, width) }
  local children = { kit.scroll("form", width, style.SPACE.md, sections) }
  local result = testResult(form, width)

  if result then
    table.insert(children, result)
  end

  local left: { UiNode } = {}

  if form.fields.id then
    table.insert(
      left,
      footer.deleteButton(self, function()
        remove(self, form)
      end)
    )
  end

  local bar = footer.question(self, form.returnTo)
    or footer.draw(left, {
      kit.button("test", noctalia.tr("conn.test"), "plug-connected", "outline", function()
        test(self, form)
      end, not form.isTesting),
      kit.button(
        "save",
        noctalia.tr(if form.isSaving then "common.saving" else "common.save"),
        "check",
        "primary",
        function()
          save(self, form)
        end,
        not form.isSaving
      ),
    })

  table.insert(children, narrow(bar, width))

  return ui.column({ flexGrow = 1, gap = style.SPACE.md }, children)
end

return table.freeze(M)
