--!strict
-- [[launcher_provider]] "hp": the noise control, the presets of the equalizer, and who has the controls.

local client = require("./lib/client.luau")
local headset = require("./lib/headset.luau")
local text = require("./ui/text.luau")

type Action = { id: string, title: string, subtitle: string, glyph: string }

local STATUS = "status"
local FIRST_SCORE, STEP = 100, 0.01
local MODES: { headset.Mode } = { "anc", "transparency", "off" }

local function addModes(list: { Action }, current: headset.Headset)
  local control = current.state.noise

  for _, mode in if control then MODES else {} do
    if control and mode ~= control.mode then
      table.insert(list, {
        id = `noise {mode}`,
        title = noctalia.tr("launcher.noise", { mode = text.mode(mode) }),
        subtitle = noctalia.tr(`noise.{mode}`),
        glyph = text.modeGlyph(mode),
      })
    end
  end
end

local function addPresets(list: { Action }, current: headset.Headset)
  local curve = current.state.equalizer

  for _, preset in if curve then current.features.equalizer.presets else {} do
    if curve and preset ~= curve.preset then
      table.insert(list, {
        id = `equalizer {preset}`,
        title = noctalia.tr("launcher.equalizer", { preset = text.preset({ preset = preset }) }),
        subtitle = "",
        glyph = "adjustments",
      })
    end
  end
end

-- In the order they have without a search.
local function actionsOf(current: headset.Headset): { Action }
  local list: { Action } = {}

  if current.status == "ready" then
    addModes(list, current)
    addPresets(list, current)
    table.insert(
      list,
      { id = "release", title = noctalia.tr("action.release"), subtitle = "", glyph = "device-mobile" }
    )
  elseif current.status == "released" or current.status == "failed" then
    local title = noctalia.tr(`resume.{current.status}`)
    table.insert(list, { id = "resume", title = title, subtitle = text.status(current), glyph = "headphones" })
  end

  return list
end

local function status(current: headset.Headset?): LauncherResult
  local control = if current then current.state.noise else nil

  return {
    id = STATUS,
    title = if current then current.name else noctalia.tr("outside.away.title"),
    subtitle = if control then text.mode(control.mode) elseif current then text.status(current) else "",
    glyph = if current then text.glyph(current) else "headphones",
    score = FIRST_SCORE + 1,
  }
end

function onQuery(typed: string)
  local current = headset.pick(client.snapshot().headsets)
  local wanted = noctalia.string.trim(typed)
  local results: { LauncherResult } = {}

  if wanted == "" then
    results[1] = status(current)
  end

  for position, action in if current then actionsOf(current) else {} do
    local score = if wanted == "" then FIRST_SCORE - position * STEP else noctalia.fuzzyScore(wanted, action.title)

    if score then
      table.insert(results, {
        id = action.id,
        title = action.title,
        subtitle = action.subtitle,
        glyph = action.glyph,
        score = score,
      })
    end
  end

  launcher.setResults(typed, results)
end

function onActivate(id: string)
  local current = headset.pick(client.snapshot().headsets)
  local op, value = string.match(id, "^(%S+) ?(.*)$")

  if current == nil or op == nil or op == STATUS then
    client.openPanel()
  elseif op == "noise" then
    client.set(current.address, op, { mode = value })
  elseif op == "equalizer" then
    client.set(current.address, op, { preset = value })
  elseif op == "release" then
    client.release(current.address)
  elseif op == "resume" then
    client.resume(current.address)
  end
end
