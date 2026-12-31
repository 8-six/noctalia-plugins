--!strict
-- The page of the capture. Its parts: the requests with the one that is open, where something comes from, two requests
-- compared, and the rules.

local compare = require("./compare.luau")
local detail = require("./detail.luau")
local find = require("./find.luau")
local flows = require("../lib/flows.luau")
local kit = require("../ui/kit.luau")
local rows = require("./table.luau")
local rules = require("../lib/rules.luau")
local rulesPart = require("./rules.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local SECTIONS: { views.Section } = { "requests", "find", "compare", "rules" }
local LIST_SHARE = 0.54 -- of the height that the bar leaves

local M = {}

-- Starts the capture, or stops writing down what passes. The browsers keep their way out either way.
function M.record(view: views.View, isNarrow: boolean): UiNode
  local capture = view.session.capture
  local isRecording = capture.state == "on" and capture.isRecording
  local name = if isRecording then "pause" elseif capture.state == "on" then "record" else "start"

  return kit.button({
    key = "record",
    glyph = if isRecording then "player-pause" else "player-record",
    text = if isNarrow then nil else noctalia.tr(`capture.{name}`),
    tooltip = if isNarrow then noctalia.tr(`capture.{name}`) else nil,
    variant = if isRecording then "outline" else "primary",
    isEnabled = capture.state ~= "starting",
    onClick = function()
      if capture.state == "on" then
        view.send("record", if isRecording then "off" else "on")
      else
        view.send("start")
      end
    end,
  })
end

local function groups(view: views.View): UiNode
  local children: { UiNode } = {}
  local errors = flows.errors(view.flows)

  for i, group in flows.GROUPS do
    local name = noctalia.tr(`groups.{group}`)
    children[i] = kit.choice(
      group,
      if group == "errors" and errors > 0 then `{name} {errors}` else name,
      view.state.group == group,
      function()
        view.update(function(state)
          state.group = group
        end)
      end
    )
  end

  return ui.row({ key = "groups", align = "center" }, children)
end

local function sections(view: views.View, ruleActions: rulesPart.Actions): UiNode
  local children: { UiNode } = {}
  local on = rules.countOn(view.state.rules)

  for i, section in SECTIONS do
    local name = noctalia.tr(`section.{section}`)
    children[i] = kit.choice(
      section,
      if section == "rules" and on > 0 then `{name} {on}` else name,
      view.state.section == section,
      function()
        view.update(function(state)
          state.section = section
        end)
      end
    )
  end

  return kit.row("sections", {
    ui.row({ key = "names", align = "center" }, children),
    kit.space(),
    if view.state.section == "rules" and #view.state.rules > 0
      then rulesPart.add(ruleActions)
      else M.record(view, false),
    kit.button({
      key = "web",
      glyph = "external-link",
      text = if style.isTextLarge() then nil else "mitmweb",
      tooltip = noctalia.tr("capture.web"),
      isEnabled = view.session.capture.state == "on",
      onClick = function()
        view.send("web")
      end,
    }),
  })
end

local function requestsPart(view: views.View, height: number, actions: detail.Actions): UiNode
  local room = height - style.CONTROL.sm - 2 * style.GAP.block - 4 * style.GAP.card
  local list = math.floor(room * LIST_SHARE)
  local width = style.inside(view.width)

  return ui.column({ key = "requests", gap = style.GAP.block, align = "stretch" }, {
    kit.row("bar", { rows.filter(view), groups(view) }),
    style.card("list", { rows.draw(view, width, list) }),
    style.card("one", { detail.draw(view, width, room - list, actions) }),
  })
end

function M.draw(view: views.View, actions: detail.Actions, ruleActions: rulesPart.Actions): UiNode
  if view.state.rule then
    return rulesPart.form(view, ruleActions)
  end

  local section = view.state.section
  local height = view.height - style.CONTROL.sm - style.GAP.block
  local part = if section == "find"
    then find.draw(view, height, actions)
    elseif section == "compare" then compare.draw(view, height, actions)
    elseif section == "rules" then rulesPart.draw(view, height, ruleActions)
    else requestsPart(view, height, actions)

  return ui.column({ key = "capture", width = view.width, gap = style.GAP.block, align = "stretch" }, {
    sections(view, ruleActions),
    part,
  })
end

return table.freeze(M)
