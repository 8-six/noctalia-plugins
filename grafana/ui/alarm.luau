--!strict
-- How an alert of Grafana looks wherever it shows: its color, its glyph, its age and its value.

local headline = require("./headline.luau")
local palette = require("./palette.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local thresholds = require("../lib/thresholds.luau")
local types = require("../lib/types.luau")

type Alert = types.Alert

local BELL = "bell-ringing"
local MOST_VALUES = 12

local M = { BELL = BELL }

function M.color(alert: Alert): string
  return if alert.isMild or alert.state == "pending" then palette.warning() else "error"
end

function M.glyph(alert: Alert): string
  if alert.state == "pending" then
    return "clock"
  end

  return if alert.isMild then "alert-triangle" else "alert-circle"
end

-- The color of a bell that counts them all. The list begins with the worst.
function M.worst(alerts: types.Alerts): string
  return M.color(alerts.list[1])
end

-- A bell and a few words, for a card or a count.
function M.bell(words: string, color: string, size: number): UiNode
  return ui.row({ key = "bell", gap = style.SPACE.xs, align = "center" }, {
    ui.glyph({ name = BELL, size = size + 1, color = color }),
    ui.label({ text = words, fontSize = size, fontWeight = "semibold", color = color, maxLines = 1 }),
  })
end

-- The bell of a card, with how long ago the alert began.
function M.mark(alert: Alert): UiNode
  return M.bell(text.since(alert.since), M.color(alert), style.TYPE.dense)
end

-- The value of the card that explains the alert, or nil when it is not certain which one does.
function M.value(alert: Alert, state: types.CardState?): string?
  local values = headline.list(state, MOST_VALUES)
  local worst = headline.worst(values, false)

  for _, value in values do
    if value.name == alert.subject then
      return value.full
    end
  end

  return if worst and (#values == 1 or worst.severity > thresholds.OK) then worst.full else nil
end

return table.freeze(M)
