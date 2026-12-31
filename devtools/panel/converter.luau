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
local rows = require("../ui/rows.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local MOST = 30000 -- letters, which take half of the time that the host gives a key stroke
local MOST_RECIPES = 12
local RANDOM = "/proc/sys/kernel/random/uuid"
local QR_SIZE = 240
local INPUT, LEAST = 84, 80 -- the height of the first text, and the least of the second
local ROW, CHOICES = 28, 8 -- how many choices show before they scroll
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

local function input(view: views.View): UiNode
  local own = view.state.converter

  return kit.editor(
    `editor{own.revision}`,
    own.typed,
    noctalia.tr("converter.example"),
    view.width,
    style.text(INPUT),
    function(typed)
      view.update(function(state)
        read(state.converter, typed)
      end)
    end
  )
end

local function stepRow(view: views.View, step: convert.Step, position: number): UiNode
  local hasFailed = view.state.converter.failed == position
  local children: { UiNode } = {
    label.value(noctalia.tr(`converter.step.{step.id}`), { key = "name", color = if hasFailed then "error" else nil }),
  }

  if step.id == "pick" then
    table.insert(
      children,
      ui.input({
        key = "way",
        value = step.value,
        placeholder = ".items[].sku",
        controlSize = "sm",
        flexGrow = 1,
        onChange = function(typed)
          change(view, function()
            step.value = typed
          end)
        end,
      })
    )
  else
    local words = if hasFailed then noctalia.tr("converter.failed") else ""
    table.insert(children, label.quiet(words, { key = "failed", color = "error", maxWidth = view.width / 2 }))
    table.insert(children, kit.space())
  end

  table.insert(
    children,
    kit.icon("remove", "x", noctalia.tr("converter.remove"), function()
      change(view, function(converter)
        table.remove(converter.steps, position)
      end)
    end)
  )

  return ui.row({ key = `step{position}{step.id}`, gap = style.SPACE.sm, align = "center" }, children)
end

-- Everything that can come next: the recipes that were kept, and each step.
local function choices(view: views.View): UiNode
  local own = view.state.converter
  local items: { rows.Item } = {}

  local function finish(steps: { convert.Step })
    change(view, function(converter)
      table.move(steps, 1, #steps, #converter.steps + 1, converter.steps)
      converter.isAdding = false
    end)
  end

  for i, recipe in own.recipes do
    table.insert(
      items,
      rows.item(
        `recipe{i}`,
        style.CONTROL.sm,
        {
          label.value(nameOf(recipe), { key = "name", maxWidth = view.width - 2 * style.CONTROL.sm }),
          kit.space(),
          kit.icon("forget", "trash", noctalia.tr("converter.forget"), function()
            view.update(function()
              table.remove(own.recipes, i)
              keepRecipes(own)
            end)
          end),
        },
        false,
        function()
          finish(convert.steps(recipe))
        end
      )
    )
  end

  for _, id in convert.STEPS do
    local name = label.value(noctalia.tr(`converter.step.{id}`), { key = "name" })
    table.insert(
      items,
      rows.item(`choice{id}`, style.text(ROW), { name }, false, function()
        finish({ { id = id, value = "" } })
      end)
    )
  end

  return rows.list("choices", view.width, CHOICES * style.text(ROW), items)
end

local function stepButtons(view: views.View): UiNode
  local own = view.state.converter
  local children: { UiNode } = {
    kit.button({
      key = "add",
      text = noctalia.tr(if own.isAdding then "cancel" else "converter.add"),
      onClick = function()
        view.update(function(state)
          state.converter.isAdding = not own.isAdding
        end)
      end,
    }),
  }

  if own.areOwn then
    table.insert(
      children,
      kit.button({
        key = "guess",
        text = noctalia.tr("converter.guess"),
        variant = "ghost",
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
        text = noctalia.tr("converter.keep"),
        variant = "ghost",
        onClick = function()
          view.update(function()
            table.insert(own.recipes, convert.steps(own.steps))
            keepRecipes(own)
          end)
        end,
      })
    )
  end

  return kit.row("add", children)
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

local MAKERS: { { id: string, make: () -> string } } = {
  { id = "uuid", make = randomId },
  { id = "password", make = randomPassword },
  {
    id = "now",
    make = function()
      return tostring(noctalia.nowMs() // 1000)
    end,
  },
}

-- What to start with instead of a text, while there is none.
local function makers(view: views.View): UiNode
  local children: { UiNode } = {
    kit.button({
      key = "paste",
      text = noctalia.tr("converter.paste"),
      variant = "primary",
      onClick = function()
        view.update(function(state)
          M.paste(state, noctalia.clipboardText() or "")
        end)
      end,
    }),
    kit.space(),
    label.quiet(noctalia.tr("converter.generate"), { key = "words" }),
  }

  for _, maker in MAKERS do
    table.insert(
      children,
      kit.button({
        key = maker.id,
        text = noctalia.tr(`converter.make.{maker.id}`),
        onClick = function()
          view.update(function(state)
            state.converter.areOwn, state.converter.steps = false, {}
            M.paste(state, maker.make())
          end)
        end,
      })
    )
  end

  return kit.row("make", children)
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

local function output(view: views.View, height: number): views.Part
  local own, width = view.state.converter, view.width
  local size = math.min(width, height, QR_SIZE)
  local isEmpty = own.output == ""

  return {
    key = "output",
    children = {
      kit.title(noctalia.tr("converter.output"), width, if own.isCut then noctalia.tr("converter.cut") else nil, {
        ui.row({ key = "buttons", gap = style.GAP.icon }, {
          ui.button({
            key = "qr",
            text = "QR",
            variant = "outline",
            selected = own.qr ~= nil,
            controlSize = "sm",
            fontSize = style.TYPE.dense,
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
            text = noctalia.tr("detail.copy"),
            isEnabled = not isEmpty,
            onClick = function()
              noctalia.copyToClipboard(own.output, "text/plain")
            end,
          }),
        }),
      }),
      if own.qr
        then ui.column({ key = "code", width = width, align = "center" }, {
          ui.image({ key = "image", path = own.qr, width = size, height = size, fit = "contain" }),
        })
        else kit.code("lines", own.lines, width, height),
    },
    gap = style.SPACE.sm,
  }
end

function M.draw(view: views.View): { views.Part }
  local own = view.state.converter
  local children: { UiNode } = { input(view) }
  local first: views.Part = { key = "input", children = children, gap = style.SPACE.xs }

  if own.typed == "" then
    first.gap = style.SPACE.sm
    table.insert(children, makers(view))
    return { first }
  end

  for i, step in own.steps do
    table.insert(children, stepRow(view, step, i))
  end

  if own.isAdding then
    table.insert(children, choices(view))
  end

  table.insert(children, stepButtons(view))
  local taken = style.text(INPUT) + (#own.steps + 2) * (style.CONTROL.sm + style.SPACE.xs) + view.between
  taken += if own.isAdding then CHOICES * style.text(ROW) else 0

  return { first, output(view, math.max(style.text(LEAST), view.height - taken - style.SPACE.sm)) }
end

return table.freeze(M)
