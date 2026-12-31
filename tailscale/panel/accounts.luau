--!strict
-- The accounts that are logged in on this computer, to change between them, and the way to add one.

local label = require("../shared/label.luau")
local link = require("../shared/link.luau")
local network = require("../lib/network.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local MOST = 4 -- without scrolling

local M = {}

-- The one being changed to counts already.
local function isChosen(current: network.Network, account: network.Account): boolean
  if current.busy == "switch" then
    return current.busyValue == account.id
  end

  return account.isSelected
end

-- nil when Tailscale does not know accounts.
function M.draw(view: views.View): UiNode?
  local current = view.network
  local width = style.inside(view.width)
  local count = #current.accounts
  local room = rows.room(width, count, MOST)
  local children: { UiNode } = {}
  local isHidden = current.hidesAccounts

  if count == 0 and not isHidden then
    return nil
  end

  for i, account in current.accounts do
    local isOn = isChosen(current, account)
    children[i] = rows.draw({
      id = `account:{account.id}`,
      mark = rows.dot(if isOn then "primary" else "on_surface_variant", not isOn),
      name = account.name,
      value = if account.tailnet == account.name then "" else account.tailnet,
      isStrong = isOn,
      onClick = function()
        if current.busy == nil and not isOn then
          view.handlers.send("switch", account.id)
        end
      end,
    }, room)
  end

  return style.card("accounts", {
    ui.row({ key = "title", align = "center" }, {
      label.value(noctalia.tr("accounts.title"), { key = "words", fontWeight = "semibold" }),
      ui.spacer({ key = "room", flexGrow = 1 }),
      link.draw("add", noctalia.tr(if isHidden then "problem.denied.button" else "accounts.add"), function()
        view.handlers.send(if isHidden then "allow" else "login")
      end),
    }),
    if isHidden
      then label.quiet(noctalia.tr("accounts.hidden"), { key = "hidden", maxWidth = width, maxLines = 2 })
      else rows.list(children, width, count, MOST),
  }, style.GAP.icon)
end

return table.freeze(M)
