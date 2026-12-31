--!strict
-- A profile of a browser as a line: its name, what it is, and the one thing that comes next.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local rows = require("../ui/rows.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local LINE = 40
local BUTTONS = 100 -- what one takes, on average

local M = {}

local function detailOf(profile: sessions.Profile): string
  if profile.state == "asking" then
    return noctalia.tr("asking.short")
  elseif profile.state == "interrupted" then
    return `{text.profile(profile)}, {noctalia.tr("profile.interrupted")}`
  elseif profile.state == "closed" then
    return `{text.profile(profile)}, {noctalia.tr("profile.used", { time = text.since(profile.usedAt) })}`
  end

  return text.profile(profile)
end

local function next(view: views.View, profile: sessions.Profile): { UiNode }
  local function button(key: string, op: "close" | "resume" | "keep" | "discard", words: string): UiNode
    return kit.button({
      key = key,
      text = noctalia.tr(words),
      onClick = function()
        view.send(op, profile.id)
      end,
    })
  end

  if profile.state == "open" then
    return { button("close", "close", "profile.close") }
  elseif profile.state == "asking" then
    return { button("discard", "discard", "asking.discard"), button("keep", "keep", "asking.keep") }
  end

  return { button("continue", "resume", "profile.continue") }
end

local function words(view: views.View, profile: sessions.Profile, width: number): (UiNode, { UiNode })
  local buttons = next(view, profile)
  local room = width - #buttons * style.text(BUTTONS)

  return ui.column({ key = "words", align = "start" }, {
    label.value(profile.name, { key = "name", maxWidth = room }),
    label.quiet(detailOf(profile), { key = "detail", maxWidth = room }),
  }),
    buttons
end

function M.line(view: views.View, profile: sessions.Profile, width: number): UiNode
  local name, buttons = words(view, profile, width)

  return ui.row({ key = profile.id, minHeight = style.text(LINE), align = "center" }, {
    name,
    kit.space(),
    kit.row("buttons", buttons),
  })
end

-- The same as a row, which opens with a click.
function M.item(view: views.View, profile: sessions.Profile, width: number, onClick: () -> ()): rows.Item
  local name, buttons = words(view, profile, width)

  return rows.item(
    `profile:{profile.id}`,
    style.text(LINE),
    { name, kit.space(), kit.row("buttons", buttons) },
    view.state.profile == profile.id,
    onClick
  )
end

return table.freeze(M)
