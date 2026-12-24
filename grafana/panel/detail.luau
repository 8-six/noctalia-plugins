--!strict
-- One card over the whole panel, with a time range that is not saved.

local cardlib = require("../lib/card.luau")
local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local picker = require("./picker.luau")
local preview = require("./preview.luau")
local style = require("../ui/style.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel

type View = { id: string, from: string? }

local HEIGHT, EXPANDED_HEIGHT = 440, 660
local TALL = "lg"

local M = {}

local views: { [Panel]: View } = setmetatable({}, { __mode = "k" }) :: any

local function patchFor(view: View): any
  local patch: any = { span = 2, height = TALL }

  if view.from then
    patch.range = { from = view.from, to = "now" }
  end

  return patch
end

local function load(self: Panel, view: View)
  context.requestPreview(self, { id = view.id, patch = patchFor(view) }, true)
end

function M.open(self: Panel, card: types.Card)
  local range: types.Range = card.range or card.source.upstream.time or ({} :: types.Range)
  local view: View = { id = card.id, from = if picker.isPreset(range.from, range.to) then range.from else nil }
  views[self] = view
  context.go(self, "detail")
  load(self, view)
  local current = self.preview

  if current then
    current.state = self.states[card.id]
  end
end

function M.card(self: Panel): types.Card?
  local view = views[self]
  return if view then context.findCard(self, view.id) else nil
end

function M.draw(self: Panel, onEdit: (types.Card) -> (), openLink: (types.Card) -> ()): UiNode
  local view, card = views[self], M.card(self)

  if view == nil or card == nil then
    context.go(self, "grid")
    return ui.spacer({ flexGrow = 1 })
  end

  local bar = {
    picker.ranges(view.from, false, function(from)
      view.from = from
      load(self, view)
    end),
    ui.spacer({ key = "gap", flexGrow = 1 }),
  }

  if cardlib.isImport(card) then
    table.insert(
      bar,
      kit.button("open", noctalia.tr("menu.open"), "external-link", "ghost", function()
        openLink(card)
      end)
    )
  end

  table.insert(
    bar,
    kit.button("edit", noctalia.tr("menu.edit"), "pencil", "secondary", function()
      onEdit(card)
    end)
  )

  return ui.column({ flexGrow = 1, gap = style.SPACE.md }, {
    ui.row({ key = "ranges", gap = style.SPACE.sm, align = "center" }, bar),
    preview.draw(self, cardlib.title(card), self.width, if self.isExpanded then EXPANDED_HEIGHT else HEIGHT),
  })
end

return table.freeze(M)
