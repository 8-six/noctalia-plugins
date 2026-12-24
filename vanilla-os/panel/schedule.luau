--!strict
-- How often Vanilla OS updates by itself. The setting is VSO's own, and changing it asks for a password.

local abroot = require("../lib/abroot.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local SELECT_WIDTH = 132

local M = {}

function M.draw(current: snapshot.Snapshot, width: number, onPick: (string) -> ()): UiNode?
  local position = table.find(abroot.SCHEDULES :: { string }, current.schedule or "")

  if position == nil then
    return nil
  end

  local labels: { string } = {}

  for i, schedule in abroot.SCHEDULES do
    labels[i] = noctalia.tr(`schedule.{schedule}`)
  end

  local select = style.text(SELECT_WIDTH)
  local room = width - 2 * SPACE.lg - select - SPACE.md

  return style.card("schedule", {
    ui.row({ key = "row", gap = SPACE.md, align = "center" }, {
      ui.column({ key = "words", width = room, align = "start" }, {
        ui.label({ text = noctalia.tr("schedule.title"), fontWeight = "medium", maxWidth = room, maxLines = 2 }),
        ui.label({
          text = noctalia.tr(if current.isSavingSchedule then "schedule.saving" else "schedule.detail"),
          fontSize = TYPE.mini,
          color = "on_surface_variant",
          maxWidth = room,
          maxLines = 2,
        }),
      }),
      ui.column({ key = "select", width = select, align = "stretch" }, {
        ui.select({
          options = labels,
          selectedIndex = position - 1,
          controlSize = "sm",
          enabled = not current.isSavingSchedule,
          onChange = function(index)
            local picked = abroot.SCHEDULES[(tonumber(index) or 0) + 1]

            if picked and picked ~= current.schedule then
              onPick(picked)
            end
          end,
        }),
      }),
    }),
  })
end

return table.freeze(M)
