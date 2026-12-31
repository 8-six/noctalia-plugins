--!strict
-- What the three designs of the progress have in common: the steps of an update and how far the one under way is.

local label = require("../shared/label.luau")
local meter = require("../ui/meter.luau")
local motion = require("./motion.luau")
local progress = require("../lib/progress.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type View = {
  system: progress.System,
  phase: snapshot.Phase,
  root: string, -- that is written
  state: motion.Motion,
  width: number,
  isLogOpen: boolean,
  onLog: () -> (), -- shows or hides the log, or opens its page
}

export type Mark = "done" | "running" | "failed" | "waiting"

local M = {}

function M.mark(view: View, step: number): Mark
  local current = view.system.step

  if step < current or view.phase == "ready" then
    return "done"
  elseif step > current then
    return "waiting"
  end

  return if view.phase == "failed" then "failed" else "running"
end

function M.color(view: View): string
  return style.color(text.look(view.phase).color)
end

function M.name(view: View, step: number): string
  return noctalia.tr(`progress.{progress.STEPS[step]}`, { root = view.root })
end

-- In seconds, also of the step under way. nil for one that has not started.
local function seconds(view: View, step: number): number?
  local startedAt = view.system.startedAt

  if step == view.system.step and startedAt then
    return progress.since(startedAt, noctalia.formatTime("%H:%M:%S"))
  end

  return view.system.seconds[step]
end

function M.time(view: View, step: number): string
  local elapsed = seconds(view, step)

  return if elapsed then text.elapsed(elapsed * 1000) else ""
end

function M.percent(view: View): string?
  local share = progress.share(view.system)

  return if share and snapshot.isBusy(view.phase) then `{share * 100 // 1}%` else nil
end

function M.speed(view: View): string?
  local download = view.system.download
  local elapsed = seconds(view, view.system.step)

  return if download
      and elapsed
      and elapsed > 0
    then noctalia.tr("progress.speed", { speed = text.bytes(download.bytes / elapsed) })
    else nil
end

-- The numbers of the step under way in one line.
local function numbers(view: View): string?
  local download, copy = view.system.download, view.system.copy

  if download then
    local parts = {
      noctalia.tr("progress.bytes", { done = text.bytes(download.bytes), total = text.bytes(download.total) }),
      noctalia.tr("progress.layers", { done = download.ended, total = download.layers }),
    }
    table.insert(parts, M.speed(view) :: any)

    return table.concat(parts, " · ")
  elseif copy then
    return noctalia.tr("progress.files", { done = text.count(copy.files), total = text.count(copy.total) })
  end

  return nil
end

function M.numbersLine(view: View, width: number): UiNode?
  local words = numbers(view)

  return if words then label.quiet(words, { key = "numbers", maxWidth = width }) else nil
end

-- How far the step under way is, or that nobody knows.
function M.meter(view: View, width: number, height: number): UiNode?
  local share = progress.share(view.system)

  if share then
    return meter.level(share, M.color(view), width, height)
  elseif style.motionSpeed() > 0 then
    return meter.running(motion.sweep(view.state), M.color(view), width, height)
  end

  return nil
end

-- All the steps in one bar, a piece for each.
function M.segments(view: View, width: number, height: number): UiNode
  local count = #progress.STEPS
  local size = (width - (count - 1) * style.GAP.mark * 2) / count
  local radius = style.round(height)
  local pieces: { UiNode } = {}

  for step = 1, count do
    local mark = M.mark(view, step)
    local color = if mark == "waiting" then style.TRACK else M.color(view)
    local inner: { UiNode } = {}

    if mark == "done" and view.phase == "failed" then
      color = "on_surface_variant"
    elseif mark == "running" then
      local share = progress.share(view.system)
      local piece = size * (share or 0.35)
      local at = if share then 0 else motion.sweep(view.state) * (size + piece) - piece
      inner[1] =
        ui.box({ key = "fill", width = piece, height = height, radius = radius, fill = color, translateX = at })
      color = style.TRACK
    end

    pieces[step] = ui.row({
      key = `step{step}`,
      width = size,
      height = height,
      radius = radius,
      fill = color,
      tooltip = M.name(view, step),
      clip = true,
    }, inner)
  end

  return ui.row({ key = "segments", width = width, gap = style.GAP.mark * 2 }, pieces)
end

function M.stepOf(view: View): string
  return noctalia.tr("progress.step", { step = view.system.step, count = #progress.STEPS })
end

return table.freeze(M)
