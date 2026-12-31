--!strict
-- What the panel says when there are no controls to show: a tool is missing, no headphones are here, or their controls do
-- not answer.

local client = require("../lib/client.luau")
local header = require("../shared/header.luau")
local headset = require("../lib/headset.luau")
local label = require("../shared/label.luau")
local mark = require("./mark.luau")
local notice = require("./notice.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

type State = {
  key: string,
  glyph: string,
  color: string?,
  turn: number?, -- in degrees, for one that spins
  title: string,
  detail: string,
  button: notice.Button?,
}

local MARK, SMALL = 60, 34
local ABOVE = 8 -- more room above and below than a card has
local MAX_LINES = 5

local GLYPHS: { [headset.Status]: string } = {
  connecting = "loader-2",
  restarting = "loader-2",
  released = "device-mobile",
  failed = "bluetooth-x",
  unsupported = "help-circle",
}

local M = {}

local function draw(state: State, width: number): UiNode
  local room = style.inside(width)
  local children = {
    mark.draw(state.glyph, state.color or "primary", MARK, state.turn),
    ui.column({ key = "words", gap = style.SPACE.xs, align = "center" }, {
      label.value(state.title, {
        key = "title",
        fontSize = style.TYPE.title,
        fontWeight = "semibold",
        textAlign = "center",
        maxWidth = room,
        maxLines = 2,
      }),
      label.quiet(state.detail, { key = "detail", textAlign = "center", maxWidth = room, maxLines = MAX_LINES }),
    }),
  }

  if state.button then
    table.insert(
      children,
      ui.column({ key = "action", width = room, align = "stretch" }, {
        notice.buttons({ state.button }),
      })
    )
  end

  return style.card({ key = state.key }, {
    ui.column({ key = "body", gap = style.SPACE.lg, paddingV = ABOVE, align = "center" }, children),
  })
end

-- The pairs that BlueZ knows, while none of them is here.
local function known(list: { headset.Headset }, width: number): UiNode
  local lines: { UiNode } = {}
  local room = style.inside(width) - SMALL - style.SPACE.md

  for i, current in list do
    local brand, model = headset.brandAndModel(current.name)

    lines[i] = ui.row({ key = current.address, gap = style.SPACE.md, align = "center" }, {
      mark.draw(text.glyph(current), "on_surface_variant", SMALL),
      ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, {
        label.value(model, { key = "model", fontWeight = "semibold", maxWidth = room }),
        label.quiet(`{brand} · {text.status(current)}`, { key = "status", maxWidth = room }),
      }),
    })
  end

  return style.card({ key = "known", gap = style.SPACE.md }, lines)
end

local function program(snapshot: client.Snapshot, turn: number, width: number): UiNode
  local reason = if snapshot.program == "running" then "none" else snapshot.program
  local isStarting = reason == "starting"

  return draw({
    key = reason,
    glyph = if isStarting then "loader-2" elseif reason == "none" then "bluetooth" else "alert-triangle",
    color = if isStarting or reason == "none" then nil else "error",
    turn = if isStarting then turn else nil,
    title = noctalia.tr(`outside.{reason}.title`),
    detail = noctalia.tr(`outside.{reason}.detail`, { tools = table.concat(snapshot.missing, ", ") }),
    button = if reason == "missing"
      then { key = "retry", label = noctalia.tr("outside.retry"), isMain = true, onClick = client.retry }
      else nil,
  }, width)
end

-- The whole panel, while no headphones are here. `turn` is where the spinner is, in degrees.
function M.page(snapshot: client.Snapshot, turn: number, width: number): { UiNode }
  if snapshot.program == "running" and #snapshot.headsets > 0 then
    return {
      header.home(noctalia.tr("title"), "", width, {}),
      draw({
        key = "away",
        glyph = "headphones-off",
        color = "on_surface",
        title = noctalia.tr("outside.away.title"),
        detail = noctalia.tr("outside.away.detail"),
      }, width),
      known(snapshot.headsets, width),
    }
  end

  return { header.home(noctalia.tr("title"), "", width, {}), program(snapshot, turn, width) }
end

-- Why headphones that are here have no controls.
function M.status(current: headset.Headset, turn: number, width: number, onResume: () -> ()): UiNode
  local status = current.status
  local glyph = GLYPHS[status] or "headphones"
  local reason = if status == "failed" and current.error == "not_found" then "not_found" else status

  return draw({
    key = status,
    glyph = glyph,
    color = if status == "failed" then "error" else nil,
    turn = if glyph == "loader-2" then turn else nil,
    title = noctalia.tr(`reason.{reason}.title`),
    detail = noctalia.tr(`reason.{reason}.detail`),
    button = if status == "released" or status == "failed"
      then { key = "resume", label = noctalia.tr(`resume.{status}`), isMain = true, onClick = onResume }
      else nil,
  }, width)
end

-- Whether something here spins.
function M.isBusy(snapshot: client.Snapshot, current: headset.Headset?): boolean
  if current then
    return GLYPHS[current.status] == "loader-2"
  end

  return snapshot.program == "starting"
end

return table.freeze(M)
