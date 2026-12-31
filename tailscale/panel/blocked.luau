--!strict
-- The card for when there is no network to show: the program is missing, its service is off, or it wants a login.

local label = require("../shared/label.luau")
local network = require("../lib/network.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local COMMAND = "sudo systemctl enable --now tailscaled"
local MAX_LINES = 4

local M = {}

function M.has(state: network.State): boolean
  return state == "missing" or state == "stopped_service" or state == "login" or state == "approval"
end

local function button(view: views.View): UiNode?
  local state = view.network.state

  if state == "login" then
    return ui.button({
      key = "login",
      glyph = "user",
      text = noctalia.tr("blocked.login.button"),
      variant = "primary",
      controlSize = "sm",
      onClick = function()
        view.handlers.send("login")
      end,
    })
  elseif state == "stopped_service" then
    local isCopied = view.copied == COMMAND

    return ui.button({
      key = "copy",
      glyph = if isCopied then "check" else "copy",
      text = noctalia.tr(if isCopied then "copied" else "blocked.stopped_service.button"),
      variant = "outline",
      controlSize = "sm",
      onClick = function()
        view.handlers.copy(COMMAND)
      end,
    })
  end

  return nil
end

function M.draw(view: views.View): UiNode
  local state = view.network.state
  local width = style.inside(view.width)
  local children = {
    label.value(noctalia.tr(`blocked.{state}.title`), { key = "title", fontWeight = "semibold", maxWidth = width }),
    label.quiet(noctalia.tr(`blocked.{state}.detail`, { command = COMMAND }), {
      key = "detail",
      maxWidth = width,
      maxLines = MAX_LINES,
    }),
  }
  table.insert(children, button(view) :: any)

  return style.card("blocked", children)
end

-- Below the connection of a tailnet that has only this computer.
function M.alone(width: number): UiNode
  local room = style.inside(width)

  return style.card("alone", {
    label.value(noctalia.tr("devices.alone"), { key = "title", fontWeight = "semibold", maxWidth = room }),
    label.quiet(noctalia.tr("devices.alone_detail"), { key = "detail", maxWidth = room, maxLines = MAX_LINES }),
  })
end

return table.freeze(M)
