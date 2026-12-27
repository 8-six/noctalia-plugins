--!strict
-- What every panel does around its layout: when it draws, and what it says without a sample.

local client = require("../lib/client.luau")
local keys = require("../lib/keys.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

export type App = { id: string, isOpen: boolean, layout: (view: views.View) -> UiNode }

local M = {}

local function message(key: string): UiNode
  return ui.column({ key = key, padding = style.GAP.group, align = "center" }, { text.quiet(noctalia.tr(key)) })
end

function M.draw(self: App)
  if not self.isOpen then
    return
  end

  local snapshot = client.snapshot()

  if snapshot == nil then
    panel.render(message("waiting"))
  elseif snapshot.sample == nil then
    panel.render(message("off"))
  else
    panel.render(self.layout(views.of(snapshot, snapshot.sample)))
  end
end

-- `id` is the one of the manifest.
function M.new(id: string, layout: (view: views.View) -> UiNode): App
  local self: App = { id = id, isOpen = false, layout = layout }

  noctalia.state.watch(keys.SNAPSHOT, function()
    M.draw(self)
  end)

  return self
end

function M.open(self: App)
  self.isOpen = true
  client.setPanelOpen(self.id, true)
  style.follow()
  M.draw(self)
end

function M.close(self: App)
  self.isOpen = false
  client.setPanelOpen(self.id, false)
end

function M.follow(self: App)
  style.follow()
  M.draw(self)
end

return table.freeze(M)
