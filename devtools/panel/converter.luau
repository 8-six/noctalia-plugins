--!strict
-- The page of the converter: a text, the steps that turn it into another, and what comes out. Nothing leaves the panel
-- but a QR code, which the shell draws from a file.

local convert = require("../lib/convert.luau")
local files = require("../lib/files.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local password = require("../lib/password.luau")
local pretty = require("../lib/pretty.luau")
local qr = require("../lib/qr.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local MOST = 30000 -- letters, which take half of the time that the host gives a key stroke
local MOST_RECIPES = 12
local INPUT, STEPS = 0.3, 0.31 -- of the width
local RANDOM = "/proc/sys/kernel/random/uuid"
local QR_SIZE = 260
local TITLE = 21
local ARROW = " → "

local M = {}

function M.new(): views.Converter
  return {
    typed = "",
    kind = "text",
    revision = 0,
    steps = {},
    areOwn = false,
    isAdding = false,
    output = "",
    lines = {},
    isCut = false,
    recipes = {},
  }
end

function M.load(state: views.State)
  local recipes: { { convert.Step } } = {}
  local saved = storage.read(files.RECIPES)

  for _, recipe in if type(saved) == "table" then saved else {} do
    local steps = convert.steps(recipe)

    if #steps > 0 then
      table.insert(recipes, steps)
    end
  end

  state.converter.recipes = recipes
end

local function dropQr(own: views.Converter)
  if own.qr then
    noctalia.removeFile(own.qr)
    own.qr = nil
  end
end

-- When the panel closes, no file stays behind.
function M.leave(state: views.State)
  dropQr(state.converter)
end

local function run(own: views.Converter)
  own.output, own.failed = convert.run(own.typed, own.steps)
  own.lines, own.isCut = pretty.lines(own.output)
  own.isCut = own.isCut or #own.typed == MOST
  dropQr(own)
end

local function read(own: views.Converter, typed: string)
  own.typed = string.sub(typed, 1, MOST)
  own.kind = convert.kind(own.typed)

  if not own.areOwn then
    own.steps = convert.guess(own.typed)
  end

  run(own)
end

-- A new text in the field.
function M.paste(state: views.State, typed: string)
  state.converter.revision += 1
  read(state.converter, typed)
end

local function change(view: views.View, act: (own: views.Converter) -> ())
  view.update(function(state)
    act(state.converter)
    state.converter.areOwn = true
    run(state.converter)
  end)
end

local function keepRecipes(own: views.Converter)
  storage.write(files.RECIPES, own.recipes)
end

local function nameOf(steps: { convert.Step }): string
  local names: { string } = {}

  for i, step in steps do
    names[i] = noctalia.tr(`converter.step.{step.id}`)
  end

  return table.concat(names, ARROW)
end

local function card(key: string, width: number, height: number, children: { UiNode }): UiNode
  local node = style.card(key, children, style.GAP.icon)
  node.props.width, node.props.height = width, height

  return node
end

local function input(view: views.View, width: number): UiNode
  local own = view.state.converter
  local room = style.inside(width)
  local top = style.CONTROL.sm + style.GAP.icon

  return card("input", width, view.height, {
    ui.row({ key = "top", height = style.CONTROL.sm, gap = style.GAP.icon, align = "center" }, {
      label.value(noctalia.tr("converter.input"), { key = "name", fontWeight = "semibold" }),
      kit.space(),
      label.quiet(
        noctalia.tr(`converter.kind.{own.kind}`),
        { key = "kind", color = "primary", visible = own.typed ~= "" }
      ),
    }),
    kit.editor(
      `editor{own.revision}`,
      own.typed,
      noctalia.tr("converter.example"),
      room,
      view.height - top - 2 * style.GAP.card,
      function(typed)
        view.update(function(state)
          read(state.converter, typed)
        end)
      end
    ),
  })
end

local function stepRow(view: views.View, step: convert.Step, position: number, width: number): UiNode
  local own = view.state.converter
  local hasFailed = own.failed == position
  local room = width - style.CONTROL.sm - 2 * style.GAP.icon
  local children: { UiNode } = {
    ui.row({ key = "row", gap = style.GAP.icon, align = "center" }, {
      label.value(noctalia.tr(`converter.step.{step.id}`), {
        key = "name",
        color = if hasFailed then "error" else nil,
        maxWidth = room,
      }),
      kit.space(),
      kit.button({
        key = "remove",
        glyph = "x",
        variant = "ghost",
        tooltip = noctalia.tr("converter.remove"),
        onClick = function()
          change(view, function(converter)
            table.remove(converter.steps, position)
          end)
        end,
      }),
    }),
  }

  if step.id == "pick" then
    table.insert(
      children,
      ui.input({
        key = "way",
        value = step.value,
        placeholder = ".items[].sku",
        controlSize = "sm",
        onChange = function(typed)
          change(view, function()
            step.value = typed
          end)
        end,
      })
    )
  end

  if hasFailed then
    table.insert(
      children,
      label.quiet(noctalia.tr("converter.failed"), { key = "failed", color = "error", maxWidth = width, maxLines = 2 })
    )
  end

  return ui.column({ key = `step{position}{step.id}`, gap = style.GAP.mark, align = "stretch" }, children)
end

-- Everything that can come next: the recipes that were kept, and each step.
local function choices(view: views.View, width: number): { UiNode }
  local own = view.state.converter
  local children: { UiNode } = {}

  local function finish(steps: { convert.Step })
    change(view, function(converter)
      table.move(steps, 1, #steps, #converter.steps + 1, converter.steps)
      converter.isAdding = false
    end)
  end

  for i, recipe in own.recipes do
    table.insert(
      children,
      ui.row({ key = `recipe{i}`, gap = style.GAP.mark, align = "center" }, {
        ui.button({
          key = "use",
          glyph = "star",
          text = nameOf(recipe),
          variant = "ghost",
          controlSize = "sm",
          fontSize = style.TYPE.dense,
          contentAlign = "start",
          width = width - style.CONTROL.sm - style.GAP.mark,
          onClick = function()
            finish(convert.steps(recipe))
          end,
        }),
        kit.button({
          key = "forget",
          glyph = "trash",
          variant = "ghost",
          tooltip = noctalia.tr("converter.forget"),
          onClick = function()
            view.update(function()
              table.remove(own.recipes, i)
              keepRecipes(own)
            end)
          end,
        }),
      })
    )
  end

  for _, id in convert.STEPS do
    table.insert(
      children,
      ui.button({
        key = id,
        text = noctalia.tr(`converter.step.{id}`),
        variant = "ghost",
        controlSize = "sm",
        fontSize = style.TYPE.dense,
        contentAlign = "start",
        onClick = function()
          finish({ { id = id, value = "" } })
        end,
      })
    )
  end

  return children
end

local function chosen(view: views.View, width: number): { UiNode }
  local own = view.state.converter
  local children: { UiNode } = {}

  for i, step in own.steps do
    table.insert(children, stepRow(view, step, i, width))
  end

  if #own.steps == 0 then
    children[1] = label.quiet(
      noctalia.tr(if own.typed == "" then "converter.hint" else "converter.no_steps"),
      { key = "hint", maxWidth = width, maxLines = 6 }
    )
  end

  if own.areOwn then
    table.insert(
      children,
      kit.button({
        key = "guess",
        glyph = "wand",
        text = noctalia.tr("converter.guess"),
        onClick = function()
          view.update(function(state)
            state.converter.areOwn = false
            read(state.converter, own.typed)
          end)
        end,
      })
    )
  end

  if own.areOwn and #own.steps > 1 and #own.recipes < MOST_RECIPES then
    table.insert(
      children,
      kit.button({
        key = "keep",
        glyph = "star",
        text = noctalia.tr("converter.keep"),
        onClick = function()
          view.update(function()
            table.insert(own.recipes, convert.steps(own.steps))
            keepRecipes(own)
          end)
        end,
      })
    )
  end

  return children
end

local function steps(view: views.View, width: number, height: number): UiNode
  local own = view.state.converter
  local room = style.inside(width)
  local list = if own.isAdding then choices else chosen

  return card("steps", width, height, {
    ui.row({ key = "top", height = style.CONTROL.sm, gap = style.GAP.icon, align = "center" }, {
      label.value(noctalia.tr("converter.steps"), { key = "name", fontWeight = "semibold" }),
      kit.space(),
      ui.button({
        key = "add",
        glyph = "plus",
        variant = "outline",
        selected = own.isAdding,
        controlSize = "sm",
        tooltip = noctalia.tr("converter.add"),
        onClick = function()
          view.update(function(state)
            state.converter.isAdding = not own.isAdding
          end)
        end,
      }),
    }),
    ui.column({ key = if own.isAdding then "choices" else "chosen", flexGrow = 1, align = "stretch" }, {
      ui.scroll(
        { key = "scroll", flexGrow = 1, gap = if own.isAdding then 0 else style.GAP.icon, align = "stretch" },
        list(view, kit.scrolled(room))
      ),
    }),
  })
end

local function randomId(): string
  return noctalia.string.trim(noctalia.readFile(RANDOM) or "")
end

-- From the random letters of several ids, whose dashes and versions are the same in all of them.
local function randomPassword(): string
  local bytes: { number } = {}

  while #bytes < password.BYTES do
    local one, other = string.match(randomId(), "^(%x+)%-.*%-(%x+)$")

    if one == nil or other == nil then
      return ""
    end

    for pair in string.gmatch(one .. other, "%x%x") do
      table.insert(bytes, tonumber(pair, 16) or 0)
    end
  end

  return password.of(bytes)
end

local MAKERS: { { id: string, glyph: string, make: () -> string } } = {
  { id = "uuid", glyph = "id", make = randomId },
  { id = "password", glyph = "key", make = randomPassword },
  {
    id = "now",
    glyph = "clock",
    make = function()
      return tostring(noctalia.nowMs() // 1000)
    end,
  },
}

local function makers(view: views.View, width: number, height: number): UiNode
  local buttons: { UiNode } = {}

  for i, maker in MAKERS do
    local name = noctalia.tr(`converter.make.{maker.id}`)
    local isShort = style.isTextLarge()
    buttons[i] = kit.button({
      key = if isShort then `{maker.id}-short` else maker.id,
      text = if isShort then nil else name,
      glyph = if isShort then maker.glyph else nil,
      tooltip = if isShort then name else nil,
      onClick = function()
        view.update(function(state)
          state.converter.areOwn, state.converter.steps = false, {}
          M.paste(state, maker.make())
        end)
      end,
    })
  end

  local node = style.card("make", {
    title.draw(noctalia.tr("converter.generate")),
    ui.row({ key = "buttons", gap = style.GAP.icon, align = "center" }, buttons),
  }, style.GAP.icon)
  node.props.width, node.props.height = width, height

  return node
end

-- Each code has a file of its own, or the shell would show the last one again.
local function toggleQr(own: views.Converter)
  local image = if own.qr then nil else qr.svg(own.output)
  local path = files.path(`{files.QR}-{noctalia.nowMs()}.svg`)
  dropQr(own)

  if image and path then
    noctalia.writeFile(path, image)
    own.qr = path
  end
end

local function output(view: views.View, width: number): UiNode
  local own = view.state.converter
  local room = style.inside(width)
  local height = view.height - style.CONTROL.sm - style.GAP.icon - 2 * style.GAP.card
  local size = math.min(room, height, QR_SIZE)
  local isEmpty = own.output == ""

  return card("output", width, view.height, {
    ui.row({ key = "top", height = style.CONTROL.sm, gap = style.GAP.icon, align = "center" }, {
      label.value(noctalia.tr("converter.output"), { key = "name", fontWeight = "semibold" }),
      label.quiet(noctalia.tr("converter.cut"), { key = "cut", visible = own.isCut }),
      kit.space(),
      ui.button({
        key = "qr",
        glyph = "qrcode",
        variant = "outline",
        selected = own.qr ~= nil,
        controlSize = "sm",
        enabled = not isEmpty and #own.output <= qr.MOST,
        tooltip = noctalia.tr("converter.qr"),
        onClick = function()
          view.update(function(state)
            toggleQr(state.converter)
          end)
        end,
      }),
      kit.button({
        key = "copy",
        glyph = "copy",
        text = noctalia.tr("detail.copy"),
        isEnabled = not isEmpty,
        onClick = function()
          noctalia.copyToClipboard(own.output, "text/plain")
        end,
      }),
    }),
    if own.qr
      then ui.column({ key = "code", width = room, height = height, align = "center", justify = "center" }, {
        ui.image({ key = "image", path = own.qr, width = size, height = size, fit = "contain" }),
      })
      else kit.code("lines", own.lines, room, height),
  })
end

function M.draw(view: views.View): UiNode
  local gap = style.GAP.block
  local room = view.width - 2 * gap
  local left, middle = room * INPUT // 1, room * STEPS // 1
  local bottom = style.text(TITLE) + style.CONTROL.sm + style.GAP.icon + 2 * style.GAP.card

  return ui.row({ key = "converter", gap = gap, align = "start" }, {
    input(view, left),
    ui.column({ key = "middle", width = middle, gap = gap, align = "stretch" }, {
      steps(view, middle, view.height - bottom - gap),
      makers(view, middle, bottom),
    }),
    output(view, room - left - middle),
  })
end

return table.freeze(M)
