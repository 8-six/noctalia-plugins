--!strict
-- What the panel says when there are no controls to show: the program is missing, no headphones are here, or their
-- controls do not answer.

local client = require("../lib/client.luau")
local header = require("./header.luau")
local headset = require("../lib/headset.luau")
local line = require("./line.luau")
local notice = require("./notice.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local GLYPHS: { [headset.Status]: string } = {
  away = "headphones-off",
  connecting = "bluetooth",
  restarting = "refresh",
  released = "device-mobile",
  failed = "bluetooth-x",
  unsupported = "help-circle",
}

local M = {}

local function known(list: { headset.Headset }, width: number): UiNode
  local room = width - 2 * style.SPACE.lg - line.BADGE - style.SPACE.md
  local rows: { UiNode } = {}

  for i, current in list do
    local brand, model = headset.brandAndModel(current.name)

    rows[i] = ui.row({ key = current.address, gap = style.SPACE.md, align = "center" }, {
      line.badge(text.glyph(current), false),
      ui.column({ key = "words", align = "start" }, {
        ui.label({ key = "title", text = model, fontWeight = "medium", maxWidth = room, maxLines = 1 }),
        ui.label({
          key = "detail",
          text = `{brand} · {text.status(current)}`,
          fontSize = style.TYPE.mini,
          color = "on_surface_variant",
          maxWidth = room,
          maxLines = 1,
        }),
      }),
    })
  end

  return style.card("known", rows)
end

local function missing(hasFailed: boolean, width: number): UiNode
  local reason = if hasFailed then "not_installed" else "missing"

  return notice.draw({
    key = "missing",
    glyph = "download",
    isError = hasFailed,
    title = noctalia.tr(`outside.{reason}.title`),
    detail = noctalia.tr(`outside.{reason}.detail`),
    buttons = {
      {
        key = "install",
        label = noctalia.tr(if hasFailed then "resume.failed" else "outside.install"),
        isMain = true,
        onClick = client.install,
      },
    },
  }, width)
end

local function installing(step: client.Step, turn: number, width: number): UiNode
  return notice.draw({
    key = "installing",
    glyph = "loader-2",
    turn = turn,
    title = noctalia.tr("outside.installing"),
    detail = noctalia.tr(`step.{step}`),
  }, width)
end

local function plain(reason: string, width: number): UiNode
  return notice.draw({
    key = reason,
    glyph = "headphones-off",
    isError = reason == "stopped",
    title = noctalia.tr(`outside.{reason}.title`),
    detail = noctalia.tr(`outside.{reason}.detail`),
  }, width)
end

-- The whole panel, while no headphones are here. `turn` is where the spinner is, in degrees.
function M.page(snapshot: client.Snapshot, turn: number, width: number): { UiNode }
  if snapshot.program == "running" and #snapshot.headsets > 0 then
    return {
      header.plain("headphones", noctalia.tr("title"), noctalia.tr("outside.away"), width),
      known(snapshot.headsets, width),
    }
  end

  local program = snapshot.program

  return {
    header.plain("headphones", noctalia.tr("title"), noctalia.tr("outside.away"), width),
    if program == "missing"
      then missing(snapshot.hasInstallFailed == true, width)
      elseif program == "installing" then installing(snapshot.step or "build", turn, width)
      else plain(if program == "running" then "none" else program, width),
  }
end

-- Why headphones that are here have no controls.
function M.status(current: headset.Headset, width: number, onResume: () -> ()): UiNode
  local status = current.status
  local buttons: { notice.Button }? = nil

  if status == "released" or status == "failed" then
    buttons = {
      { key = "resume", label = noctalia.tr(`resume.{status}`), isMain = true, onClick = onResume },
    }
  end

  return notice.draw({
    key = status,
    glyph = GLYPHS[status],
    isError = status == "failed",
    title = noctalia.tr(`reason.{status}.title`),
    detail = noctalia.tr(`reason.{status}.detail`),
    buttons = buttons,
  }, width)
end

return table.freeze(M)
