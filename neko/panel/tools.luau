--!strict
-- The page for what is seldom needed: what this computer has, the password of the admin, the saved
-- logins, the settings and the logs.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local room = require("../lib/room.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local ROW, GLYPH, RADIUS = 48, 18, 8

local M = {}

local function small(key: string, words: string, variant: any, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    text = words,
    variant = variant,
    controlSize = "sm",
    fontSize = style.TYPE.dense,
    contentAlign = "center",
    onClick = onClick,
  })
end

local function check(view: views.View, found: room.Check, width: number): UiNode
  local words = width - GLYPH - style.GAP.block
  local bad = if found.isOptional then "secondary" else "error"
  local fix = found.fix

  return ui.row({ key = found.name, gap = style.GAP.block, align = "start" }, {
    ui.glyph({
      key = "mark",
      name = if found.isOk then "circle-check" elseif found.isOptional then "info-circle" else "circle-x",
      size = GLYPH,
      color = if found.isOk then style.ON else bad,
    }),
    ui.column(
      { key = "words", width = words, gap = style.GAP.mark, align = "start" },
      {
        label.value(noctalia.tr(`checks.{found.name}`), { key = "name", maxWidth = words }),
        label.quiet(found.detail, {
          key = "detail",
          maxWidth = words,
          maxLines = 5,
          visible = found.detail ~= "",
        }),
        if fix
          then small("fix", noctalia.tr(`fix.{fix}`), "outline", function()
            view.handlers.send("fix", fix)
          end)
          else nil,
      } :: any
    ),
  })
end

local function diagnosis(view: views.View): UiNode
  local width = style.inside(view.width)
  local children = {
    label.value(noctalia.tr("checks.title"), { key = "title", fontWeight = "semibold" }),
  }

  if view.room.checks == nil then
    table.insert(children, label.quiet(noctalia.tr("checks.running"), { key = "running", maxWidth = width }))
  end

  for _, found in view.room.checks or {} do
    table.insert(children, check(view, found, width))
  end

  return style.card("diagnosis", children)
end

-- One browser with saved logins. The button asks once more, since nothing brings them back.
local function saving(view: views.View, id: string, width: number): UiNode
  local handlers = view.handlers
  local isInUse = view.room.state == "on" and view.room.image == id
  local children: { UiNode } = {
    label.value(text.image(id), { key = "name", flexGrow = 1, maxWidth = width / 3 }),
  }

  if isInUse then
    table.insert(children, label.quiet(noctalia.tr("saved.in_use"), { key = "use" }))
  elseif view.forgetting == id then
    table.insert(
      children,
      small("keep", noctalia.tr("saved.keep"), "ghost", function()
        handlers.askForget(nil)
      end)
    )
    table.insert(
      children,
      small("forget", noctalia.tr("saved.sure"), "destructive", function()
        handlers.askForget(nil)
        handlers.send("forget", id)
      end)
    )
  else
    table.insert(
      children,
      small("ask", noctalia.tr("saved.forget"), "outline", function()
        handlers.askForget(id)
      end)
    )
  end

  return ui.row({ key = id, width = width, gap = style.GAP.icon, align = "center" }, children)
end

local function saved(view: views.View): UiNode
  local width = style.inside(view.width)
  local children = {
    label.value(noctalia.tr("saved.title"), { key = "title", fontWeight = "semibold" }),
  }

  for _, id in view.room.saved do
    table.insert(children, saving(view, id, width))
  end

  return style.card("saved", children)
end

-- The browsers that were downloaded. An open room has its own in use, and another one downloads again when it is started.
local function downloaded(view: views.View): UiNode
  local width = style.inside(view.width)
  local record = view.room.record
  local children: { UiNode } = {
    label.value(noctalia.tr("images.title"), { key = "title", fontWeight = "semibold" }),
  }

  for _, image in view.room.images do
    local isInUse = record ~= nil and record.image == image.browser and record.usesNvidia == image.usesNvidia
    local name = if image.browser then text.image(image.browser) else noctalia.tr("images.old")
    table.insert(
      children,
      ui.row({ key = image.id .. name, width = width, gap = style.GAP.icon, align = "center" }, {
        label.value(if image.usesNvidia then `{name} · NVIDIA` else name, { key = "name", maxWidth = width / 2 }),
        ui.spacer({ key = "room", flexGrow = 1 }),
        label.quiet(image.size, { key = "size" }),
        if isInUse
          then label.quiet(noctalia.tr("saved.in_use"), { key = "use" })
          else small("remove", noctalia.tr("images.remove"), "outline", function()
            view.handlers.send("remove", image.id)
          end),
      })
    )
  end

  return style.card("images", children)
end

local function action(key: string, glyph: string, width: number, onClick: () -> ()): UiNode
  local padding = style.GAP.icon
  local words = width - GLYPH - style.GAP.block

  return lit.on(
    key,
    ui.row({
      key = key,
      width = width + 2 * padding,
      height = style.text(ROW),
      paddingH = padding,
      gap = style.GAP.block,
      radius = style.softened(RADIUS),
      align = "center",
      translateX = -padding,
      onClick = onClick,
    }, {
      ui.glyph({ key = "glyph", name = glyph, size = GLYPH, color = "on_surface_variant" }),
      ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
        label.value(noctalia.tr(`tools.{key}.title`), { key = "title", maxWidth = words }),
        label.quiet(noctalia.tr(`tools.{key}.detail`), { key = "detail", maxWidth = words }),
      }),
    })
  )
end

local function actions(view: views.View): UiNode
  local width = style.inside(view.width)
  local handlers = view.handlers
  local children = {
    action("settings", "settings", width, noctalia.openSettings),
  }

  if view.room.state == "on" then
    table.insert(
      children,
      1,
      action("admin", if view.copied == "admin" then "check" else "key", width, function()
        handlers.copy("admin")
      end)
    )
    table.insert(
      children,
      action("apply", "refresh", width, function()
        handlers.show(nil)
        handlers.send("up", view.room.image)
      end)
    )
  end

  if view.room.state == "on" or view.room.problem then
    table.insert(
      children,
      action("logs", "terminal-2", width, function()
        handlers.send("logs")
      end)
    )
  end

  return style.card("actions", children, 0)
end

function M.draw(view: views.View): { UiNode }
  local children = { diagnosis(view), actions(view) }

  if #view.room.saved > 0 then
    table.insert(children, saved(view))
  end

  if #view.room.images > 0 then
    table.insert(children, downloaded(view))
  end

  return children
end

return table.freeze(M)
