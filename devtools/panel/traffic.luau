--!strict
-- The window of the traffic. Its views: the requests with the one that is open, where something comes from, two
-- requests compared, and the rules.

local compare = require("./compare.luau")
local detail = require("./detail.luau")
local find = require("./find.luau")
local flows = require("../lib/flows.luau")
local header = require("../shared/header.luau")
local kit = require("../ui/kit.luau")
local rows = require("./table.luau")
local rules = require("../lib/rules.luau")
local rulesPart = require("./rules.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local SECTIONS: { views.Section } = { "requests", "find", "compare", "rules" }
local LIST_SHARE = 0.46 -- of the height that the bars leave

local M = {}

-- For the top of the window.
function M.buttons(view: views.View): { UiNode }
  local capture = view.session.capture

  if capture.state ~= "on" then
    return {}
  end

  local record = if capture.isRecording then "pause" else "record"

  local function button(key: string, glyph: string, isEnabled: boolean, op: "record" | "clear" | "har" | "web" | "stop")
    return header.button(key, glyph, noctalia.tr(`header.{key}`), function()
      view.send(op, if op ~= "record" then nil elseif capture.isRecording then "off" else "on")
    end, isEnabled)
  end

  return {
    button(record, if capture.isRecording then "player-pause" else "player-record", true, "record"),
    button("clear", "eraser", capture.count > 0, "clear"),
    button("har", "device-floppy", capture.count > 0, "har"),
    button("web", "external-link", true, "web"),
    button("stop", "power", true, "stop"),
  }
end

local function groups(view: views.View): UiNode
  local names: { kit.View } = {}
  local errors = flows.errors(view.flows)

  for i, group in flows.GROUPS do
    local words = noctalia.tr(`groups.{group}`)
    names[i] = { id = group, words = if group == "errors" and errors > 0 then `{words} {errors}` else words }
  end

  return kit.views("groups", names, view.state.group, function(id)
    view.update(function(state)
      state.group = id :: flows.Group
    end)
  end)
end

local function sections(view: views.View): UiNode
  local names: { kit.View } = {}
  local on = rules.countOn(view.state.rules)

  for i, section in SECTIONS do
    local words = noctalia.tr(`section.{section}`)
    names[i] = { id = section, words = if section == "rules" and on > 0 then `{words} {on}` else words }
  end

  return kit.views("sections", names, view.state.section, function(id)
    view.update(function(state)
      state.section = id :: views.Section
    end)
  end)
end

-- While nothing was captured: how to begin.
local function beginning(view: views.View): { UiNode }
  local capture = view.session.capture

  if capture.state == "on" then
    return { kit.note("words", noctalia.tr("table.empty"), view.width) }
  end

  return {
    kit.row("start", {
      kit.button({
        key = "start",
        text = noctalia.tr("capture.start"),
        variant = "primary",
        isEnabled = capture.state == "off",
        onClick = function()
          view.send("start")
        end,
      }),
    }),
  }
end

local function requestsPart(view: views.View, height: number, actions: detail.Actions): { views.Part }
  if #view.flows == 0 then
    return { { key = "requests", children = beginning(view) } }
  end

  local bar = style.CONTROL.sm + style.SPACE.sm
  local most = height - bar

  if view.state.number then
    most = math.floor((most - view.between) * LIST_SHARE)
  end

  local list = rows.heightOf(view, most)
  local rest = height - bar - view.between - list
  local parts: { views.Part } = {
    {
      key = "requests",
      children = { kit.row("bar", { rows.filter(view), groups(view) }), rows.draw(view, view.width, most) },
      gap = style.SPACE.sm,
    },
  }
  table.insert(parts, detail.draw(view, rest, actions) :: any)

  return parts
end

function M.draw(view: views.View, actions: detail.Actions, ruleActions: rulesPart.Actions): { views.Part }
  if view.state.rule then
    return { rulesPart.form(view, ruleActions) }
  end

  local section = view.state.section
  local height = view.height - style.CONTROL.sm - view.between
  local parts = if section == "find"
    then find.draw(view, height, actions)
    elseif section == "compare" then compare.draw(view, height, actions)
    elseif section == "rules" then rulesPart.draw(view, height, ruleActions)
    else requestsPart(view, height, actions)

  table.insert(parts, 1, { key = "sections", children = { sections(view) } })

  return parts
end

return table.freeze(M)
