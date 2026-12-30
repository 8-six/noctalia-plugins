--!strict
-- What every panel does around its layout: when it draws, and what it says without a sample.

local client = require("../lib/client.luau")
local keys = require("../lib/keys.luau")
local label = require("../shared/label.luau")
local mirror = require("../shared/mirror.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

export type App = {
  id: string,
  isOpen: boolean,
  isDirty: boolean, -- waits for the next frame
  view: views.View?, -- of the last sample, kept while a card is dragged
  layout: (view: views.View) -> UiNode,
}

local M = {}

local function message(key: string): UiNode
  return ui.column({ key = key, padding = style.GAP.group, align = "center" }, { label.quiet(noctalia.tr(key)) })
end

function M.draw(self: App)
  if not self.isOpen then
    return
  end

  self.isDirty = false
  local view = self.view

  if view then
    panel.render(self.layout(view))
    return
  end

  local snapshot = client.snapshot()

  if snapshot == nil then
    panel.render(message("waiting"))
  elseif snapshot.sample == nil then
    panel.render(message("off"))
  else
    local current = views.of(snapshot, snapshot.sample)
    self.view = current
    panel.render(self.layout(current))
  end
end

-- Draws once at the next frame, however many things changed.
function M.invalidate(self: App)
  if self.isOpen and not self.isDirty then
    self.isDirty = true
    panel.setNeedsFrameTick(true)
  end
end

-- With another sample or other settings.
function M.renew(self: App)
  self.view = nil
  M.draw(self)
end

-- `id` is the one of the manifest.
function M.new(id: string, layout: (view: views.View) -> UiNode): App
  local self: App = { id = id, isOpen = false, isDirty = false, layout = layout }

  mirror.watch(keys.SNAPSHOT, function()
    M.renew(self)
  end)

  return self
end

function M.open(self: App)
  self.isOpen = true
  self.isDirty = false
  client.setPanelOpen(self.id, true)
  style.follow()
  M.renew(self)
end

function M.close(self: App)
  self.isOpen, self.isDirty = false, false
  client.setPanelOpen(self.id, false)
  panel.setNeedsFrameTick(false)
end

function M.follow(self: App)
  style.follow()
  M.renew(self)
end

return table.freeze(M)
