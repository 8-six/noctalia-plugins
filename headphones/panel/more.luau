--!strict
-- The page with the settings that are rarely changed, and what to say about a problem.

local field = require("./field.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local pills = require("./pills.luau")
local report = require("../lib/report.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local SPACE = style.SPACE
local TIMERS = { 0, 15, 30, 60, 90, 120, 240 }
local PILLS = 190
local BALANCE_LIMIT, BALANCE_STEP = 100, 5

local M = {}

-- `none` is the word for 0.
local function minutes(none: string): (number) -> string
  return function(count)
    return if count == 0 then none else noctalia.tr("minutes.some", { count = count })
  end
end

-- A list of numbers, with the one in use even when it is not among the usual ones.
local function numbers(
  view: views.View,
  key: string,
  usual: { number },
  labelOf: (number) -> string,
  detail: string?,
  width: number
): UiNode?
  local value = views.value(view, key)
  local chosen: number? = if type(value) == "table" then value.minutes else value

  if chosen == nil then
    return nil
  end

  local options = table.clone(usual)

  if not table.find(options, chosen) then
    table.insert(options, chosen)
    table.sort(options)
  end

  local labels: { string } = {}

  for i, number in options do
    labels[i] = labelOf(number)
  end

  local select = field.select(labels, table.find(options, chosen), function(picked)
    view.change(key, options[picked])
  end)

  return field.draw(key, detail, select, field.SELECT, width)
end

-- A few words side by side.
local function words(view: views.View, key: string, values: { any }?, value: any, width: number): UiNode?
  if values == nil or value == nil then
    return nil
  end

  local options: { pills.Pill } = {}
  local byName: { [string]: any } = {}

  for i, option in values do
    local name = tostring(option)
    byName[name] = option
    options[i] = { value = name, name = noctalia.tr(`{key}.{name}`) }
  end

  local control = pills.draw({
    key = key,
    pills = options,
    picked = tostring(value),
    width = PILLS,
    ink = "on_surface",
    onPick = function(name)
      view.change(key, byName[name])
    end,
  })

  return field.draw(key, nil, control, PILLS, width)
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
      label.quiet(text.balance(value), { key = "value" }),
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

local function spatial(view: views.View, width: number): UiNode?
  local isOn: boolean? = views.value(view, "spatial")

  if isOn == nil then
    return nil
  end

  return field.switch("spatial", isOn, width, function(wanted)
    view.change("spatial", wanted)
  end)
end

local function sound(view: views.View, width: number): { UiNode }
  local features = view.current.features
  local fields: { UiNode } = {}

  -- A missing one inserts nothing.
  table.insert(fields, spatial(view, width) :: any)
  table.insert(fields, balance(view, width) :: any)
  table.insert(
    fields,
    words(view, "prompt_volume", features.prompt_volumes, views.value(view, "prompt_volume"), width) :: any
  )
  table.insert(fields, words(view, "language", features.languages, views.value(view, "language"), width) :: any)

  return fields
end

local function power(view: views.View, width: number): { UiNode }
  local never, off = noctalia.tr("minutes.never"), noctalia.tr("minutes.off")
  local running = view.current.state.timer
  local left = if running and running.minutes > 0 then noctalia.tr("timer.left", { count = running.left }) else nil
  local fields: { UiNode } = {}

  table.insert(
    fields,
    numbers(view, "idle_power_off", view.current.features.idle_power_off or {}, minutes(never), nil, width) :: any
  )
  table.insert(fields, numbers(view, "timer", TIMERS, minutes(off), left, width) :: any)

  return fields
end

local function version(): string
  return string.match(noctalia.readFile("plugin.toml") or "", '\nversion = "([^"]+)"') or "?"
end

local function about(view: views.View, width: number): UiNode
  local current = view.current

  return style.card({ key = "about" }, {
    title.draw(noctalia.tr("more.about")),
    ui.column({ key = "firmware", gap = style.GAP.mark, align = "start" }, {
      label.quiet(noctalia.tr("diagnostics.firmware"), { key = "title" }),
      label.value(current.state.firmware or noctalia.tr("unknown"), { key = "value", maxWidth = width }),
    }),
    ui.button({
      key = "copy",
      text = noctalia.tr(if view.hasCopied then "diagnostics.copied" else "diagnostics.copy"),
      glyph = if view.hasCopied then "check" else "copy",
      fontSize = style.TYPE.caption,
      variant = "outline",
      controlSize = "sm",
      contentAlign = "center",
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
    end),
  }

  for i, fields in { sound(view, room), power(view, room) } do
    if #fields > 0 then
      local name = if i == 1 then "sound" else "power"
      table.insert(cards, style.card({ key = name }, { title.draw(noctalia.tr(`more.{name}`)), field.list(fields) }))
    end
  end

  table.insert(cards, about(view, room))

  return cards
end

return table.freeze(M)
