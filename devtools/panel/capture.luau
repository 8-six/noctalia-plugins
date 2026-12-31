--!strict
-- The page of the capture: the table with its filters, and the request that is open below it.

local detail = require("./detail.luau")
local flows = require("../lib/flows.luau")
local kit = require("../ui/kit.luau")
local rows = require("./table.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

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

function M.filter(view: views.View): UiNode
  return ui.input({
    key = "filter",
    value = view.state.typed,
    placeholder = noctalia.tr("capture.filter"),
    controlSize = "sm",
    flexGrow = 1,
    onChange = function(typed)
      view.update(function(state)
        state.typed = typed
      end)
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

function M.draw(view: views.View, onRepeat: () -> ()): UiNode
  local bar = style.CONTROL.sm
  local room = view.height - bar - 2 * style.GAP.block - 4 * style.GAP.card
  local list = math.floor(room * LIST_SHARE)
  local width = style.inside(view.width)

  return ui.column({ key = "capture", width = view.width, gap = style.GAP.block, align = "stretch" }, {
    kit.row("bar", {
      M.record(view, false),
      M.filter(view),
      groups(view),
      kit.button({
        key = "web",
        glyph = "external-link",
        text = "mitmweb",
        tooltip = noctalia.tr("capture.web"),
        isEnabled = view.session.capture.state == "on",
        onClick = function()
          view.send("web")
        end,
      }),
    }),
    style.card("list", { rows.draw(view, width, list) }),
    style.card("one", { detail.draw(view, width, room - list, onRepeat) }),
  })
end

return table.freeze(M)
