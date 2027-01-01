--!strict
-- The icon of a bar widget while something is on its way: it goes back and forth between how it looks when it is off and
-- its own color. It stays in that color when the shell does not move.

export type Pulse = { rest: number, interval: number, isBusy: boolean }

local OFF, OFF_ALPHA = "on_surface_variant", 0.5 -- of every icon here that is off
local PERIOD_MS, FRAME_MS = 1400, 50

local M = {}

-- `rest` is the time between two updates of the widget otherwise.
function M.new(rest: number): Pulse
  noctalia.setUpdateInterval(rest)

  return { rest = rest, interval = rest, isBusy = false }
end

-- From 0, as it looks when it is off, to 1.
function M.share(now: number): number
  return 0.5 + 0.5 * math.cos(now % PERIOD_MS / PERIOD_MS * 2 * math.pi)
end

-- Whether the widget has to draw again in each update.
function M.isMoving(self: Pulse): boolean
  return self.isBusy and noctalia.getSetting("shell.animation.enabled") ~= false
end

-- Call it in each draw. `rest` replaces the one from before.
function M.set(self: Pulse, isBusy: boolean, rest: number?)
  self.isBusy, self.rest = isBusy, rest or self.rest
  local wanted = if M.isMoving(self) then FRAME_MS else self.rest

  if wanted ~= self.interval then
    self.interval = wanted
    noctalia.setUpdateInterval(wanted)
  end
end

local function faded(color: string, alpha: number): string
  return string.format("%s/%.2f", color, alpha)
end

-- For a mark that is not an icon.
function M.color(self: Pulse, color: string): string
  return if M.isMoving(self) then faded(color, M.share(noctalia.nowMs())) else color
end

function M.glyph(self: Pulse, name: string, size: number, color: string): UiNode
  if not M.isMoving(self) then
    return ui.glyph({ key = "icon", name = name, size = size, color = color })
  end

  local share = M.share(noctalia.nowMs())

  local function layer(key: string, shown: string, x: number): UiNode
    return ui.row({ key = key, width = size, align = "center", justify = "center", translateX = x }, {
      ui.glyph({ name = name, size = size, color = shown }),
    })
  end

  return ui.row({ key = "pulse", width = size, gap = 0, align = "center" }, {
    layer("off", faded(OFF, OFF_ALPHA * (1 - share)), 0),
    layer("on", faded(color, share), -size),
  })
end

return table.freeze(M)
