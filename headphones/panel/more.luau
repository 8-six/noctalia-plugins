--!strict
-- The page with the settings that are rarely changed, and what to say about a problem.

local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local line = require("./line.luau")
local picker = require("./picker.luau")
local report = require("../lib/report.luau")
local style = require("../ui/style.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local SPACE = style.SPACE
local TIMERS = { 0, 15, 30, 60, 90, 120, 240 }
local BALANCE_LIMIT, BALANCE_STEP = 100, 5
local MIDDLE = 50

local M = {}

-- `none` is the word for 0.
local function minutes(none: string): (number) -> string
  return function(count)
    return if count == 0 then none else noctalia.tr("minutes.some", { count = count })
  end
end

-- A list of numbers, with the one in use even when it is not among the usual ones.
local function numberPicker(
  view: views.View,
  key: string,
  numbers: { number },
  labelOf: (number) -> string,
  detail: string?,
  width: number
): UiNode?
  local value = views.value(view, key)
  local chosen: number? = if type(value) == "table" then value.minutes else value

  if chosen == nil then
    return nil
  end

  local options = table.clone(numbers)

  if not table.find(options, chosen) then
    table.insert(options, chosen)
    table.sort(options)
  end

  local labels: { string } = {}

  for i, number in options do
    labels[i] = labelOf(number)
  end

  return picker.draw(
    key,
    noctalia.tr(`setting.{key}`),
    detail,
    labels,
    table.find(options, chosen),
    width,
    function(picked)
      view.change(key, options[picked])
    end
  )
end

-- "Right +50%" for 75: how much louder a side is, from the middle to the end.
local function lean(value: number): string
  if value == MIDDLE then
    return noctalia.tr("balance.middle")
  end

  local side = if value > MIDDLE then "right" else "left"

  return noctalia.tr(`balance.{side}`, { percent = math.round(math.abs(value - MIDDLE) / MIDDLE * 100) })
end

local function balance(view: views.View, width: number): UiNode?
  local value: number? = views.value(view, "balance")

  if value == nil then
    return nil
  end

  local function side(key: string): UiNode
    return label.quiet(noctalia.tr(`battery.{key}`), { key = key })
  end

  return ui.column({ key = "balance", gap = SPACE.xs, align = "stretch" }, {
    ui.row({ key = "words", justify = "space_between", align = "center" }, {
      label.value(noctalia.tr("setting.balance"), { key = "title" }),
      label.quiet(lean(value), { key = "value" }),
    }),
    ui.row({ key = "row", width = width, gap = SPACE.sm, align = "center" }, {
      side("left"),
      ui.slider({
        key = "slider",
        min = 0,
        max = BALANCE_LIMIT,
        step = BALANCE_STEP,
        value = value,
        controlSize = "sm",
        flexGrow = 1,
        onChange = function(position)
          local wanted = tonumber(position)

          if wanted and wanted ~= value then
            view.drag("balance", math.round(wanted))
          end
        end,
        onDragEnd = view.drop,
      }),
      side("right"),
    }),
  })
end

local function sound(view: views.View, width: number): { UiNode }
  local children: { UiNode } = {}
  local spatial: boolean? = views.value(view, "spatial")

  if spatial ~= nil then
    table.insert(
      children,
      line.toggle(
        "spatial",
        nil,
        noctalia.tr("setting.spatial"),
        noctalia.tr("detail.spatial"),
        spatial,
        width,
        function(isOn)
          view.change("spatial", isOn)
        end
      )
    )
  end

  local slider = balance(view, width)

  if slider then
    table.insert(children, slider)
  end

  local prompts = numberPicker(view, "prompt_volume", view.current.features.prompt_volumes or {}, function(volume)
    return noctalia.tr(`volume.{volume}`)
  end, nil, width)

  if prompts then
    table.insert(children, prompts)
  end

  local languages = view.current.features.languages or {}
  local language: string? = views.value(view, "language")

  if language and #languages > 0 then
    local labels: { string } = {}

    for i, code in languages do
      labels[i] = noctalia.tr(`language.{code}`)
    end

    table.insert(
      children,
      picker.draw(
        "language",
        noctalia.tr("setting.language"),
        nil,
        labels,
        table.find(languages, language),
        width,
        function(picked)
          view.change("language", languages[picked])
        end
      )
    )
  end

  return children
end

local function power(view: views.View, width: number): { UiNode }
  local children: { UiNode } = {}
  local idle = numberPicker(
    view,
    "idle_power_off",
    view.current.features.idle_power_off or {},
    minutes(noctalia.tr("minutes.never")),
    nil,
    width
  )
  local running = view.current.state.timer
  local left = if running and running.minutes > 0 then noctalia.tr("timer.left", { count = running.left }) else nil
  local timer = numberPicker(view, "timer", TIMERS, minutes(noctalia.tr("minutes.off")), left, width)

  if idle then
    table.insert(children, idle)
  end

  if timer then
    table.insert(children, timer)
  end

  return children
end

local function version(): string
  return string.match(noctalia.readFile("plugin.toml") or "", '\nversion = "([^"]+)"') or "?"
end

local function diagnostics(view: views.View, width: number): UiNode
  local current = view.current

  return ui.row({ key = "diagnostics", gap = SPACE.md, align = "center" }, {
    ui.column({ key = "words", flexGrow = 1, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr("diagnostics.firmware"), { key = "title" }),
      label.quiet(current.state.firmware or noctalia.tr("unknown"), {
        key = "firmware",
        maxWidth = width / 2,
        maxLines = 2,
      }),
    }),
    ui.button({
      key = "copy",
      text = noctalia.tr(if view.hasCopied then "diagnostics.copied" else "diagnostics.copy"),
      glyph = if view.hasCopied then "check" else "copy",
      fontSize = style.TYPE.caption,
      variant = "outline",
      controlSize = "sm",
      tooltip = noctalia.tr("diagnostics.detail"),
      onClick = function()
        view.copy(report.text(current, version()))
      end,
    }),
  })
end

function M.draw(view: views.View): { UiNode }
  local room = style.inside(view.width)
  local cards = {
    header.page(noctalia.tr("page.more"), function()
      view.show("main")
    end, {}),
  }

  local groups = { { name = "sound", lines = sound(view, room) }, { name = "power", lines = power(view, room) } }

  for _, group in groups do
    if #group.lines > 0 then
      local words = title.draw(noctalia.tr(`more.{group.name}`))
      table.insert(cards, style.card({ key = group.name }, { words, line.list(group.lines) }))
    end
  end

  table.insert(cards, style.card({ key = "diagnostics" }, { diagnostics(view, room) }))

  return cards
end

return table.freeze(M)
