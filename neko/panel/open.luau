--!strict
-- The panel while a room is open: the browser that runs, the invitation, and who is watching.

local images = require("../lib/images.luau")
local label = require("../shared/label.luau")
local people = require("./people.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tile = require("./tile.luau")
local views = require("./view.luau")

local PADDING, GAP = 16, 8
local MARK = 44

local M = {}

local function buttons(view: views.View, width: number): UiNode
  local handlers = view.handlers
  local confirms = style.config().confirmsClose
  local isAsking = confirms == "always" or confirms == "people" and #(view.room.people or {}) > 0

  if view.isConfirming then
    local half = (width - GAP) / 2

    return ui.row({ key = "buttons", gap = GAP }, {
      tile.button("stay", "arrow-left", noctalia.tr("stage.stay"), half, false, function()
        handlers.confirm(false)
      end),
      tile.button("close", "power", noctalia.tr("stage.close"), half, true, function()
        handlers.confirm(false)
        handlers.send("down")
      end),
    })
  end

  local each = (width - 2 * GAP) / 3

  return ui.row({ key = "buttons", gap = GAP }, {
    tile.button("open", "external-link", noctalia.tr("stage.open"), each, true, function()
      handlers.send("open")
    end),
    tile.button("change", "switch-horizontal", noctalia.tr("stage.change"), each, false, function()
      handlers.show("browsers")
    end),
    tile.button("stop", "power", noctalia.tr("stage.close"), each, false, function()
      if isAsking then
        handlers.confirm(true)
      else
        handlers.send("down")
      end
    end),
  })
end

local function stage(view: views.View): UiNode
  local current = view.room
  local image = images.find(current.image)
  local width = view.width - 2 * PADDING
  local words = width - MARK - style.SPACE.md
  local count = #(current.people or {})
  local look = style.stage()
  local detail = text.detail(current)

  if view.isConfirming then
    detail = if count > 0 then noctalia.trp("stage.confirm", count) else noctalia.tr("stage.confirm_empty")
  end

  return ui.column({
    key = "stage",
    width = view.width,
    padding = PADDING,
    gap = PADDING,
    radius = style.radius(style.RADIUS.xl),
    fill = look.fill,
    border = look.border,
    align = "start",
  }, {
    ui.row({ key = "browser", gap = style.SPACE.md, align = "center" }, {
      tile.mark(if image then image.glyph else "world", look.mark),
      ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
        label.value(text.image(current.image), {
          key = "name",
          fontSize = style.TYPE.header,
          fontWeight = "bold",
          color = look.ink,
          maxWidth = words,
        }),
        label.quiet(detail, { key = "detail", color = `{look.ink}/0.8`, maxWidth = words, maxLines = 2 }),
      }),
    }),
    buttons(view, width),
  })
end

local function invitation(view: views.View): UiNode
  local record = view.room.record
  local shared = if record then record.shared else nil
  local handlers = view.handlers

  if shared == nil then
    local width = style.inside(view.width)

    return style.card("alone", {
      label.value(noctalia.tr("invite.alone"), { key = "title", fontWeight = "semibold", maxWidth = width }),
      label.quiet(text.alone(record), {
        key = "detail",
        maxWidth = width,
        maxLines = 5,
      }),
    }, style.GAP.icon)
  end

  local half = (view.width - style.GAP.block) / 2

  return ui.row({ key = "invite", gap = style.GAP.block }, {
    tile.small({
      key = "invitation",
      glyph = "send",
      title = noctalia.tr(if view.copied == "invitation" then "copied" else "invite.title"),
      detail = noctalia.tr("invite.detail"),
      isMarked = view.copied == "invitation",
      onClick = function()
        handlers.copy("invitation")
      end,
    }, half),
    tile.small({
      key = "link",
      glyph = "link",
      title = noctalia.tr(if view.copied == "link" then "copied" else "invite.link"),
      detail = text.host(shared),
      isMarked = view.copied == "link",
      onClick = function()
        handlers.copy("link")
      end,
    }, half),
  })
end

-- Something to do about the room, with its button at the end.
local function offer(
  key: string,
  view: views.View,
  title: string,
  detail: string,
  button: string,
  run: () -> ()
): UiNode
  local room = 100
  local width = style.inside(view.width) - room - style.GAP.block

  return style.card(key, {
    ui.row({ key = "line", gap = style.GAP.block, align = "center" }, {
      ui.column({ key = "words", width = width, gap = style.GAP.mark, align = "start" }, {
        label.value(title, { key = "title", fontWeight = "semibold", maxWidth = width }),
        label.quiet(detail, { key = "detail", maxWidth = width, maxLines = 4 }),
      }),
      ui.button({
        key = key,
        width = room,
        text = button,
        variant = "outline",
        controlSize = "sm",
        fontSize = style.TYPE.dense,
        contentAlign = "center",
        onClick = run,
      }),
    }),
  })
end

local function update(view: views.View): UiNode
  local title, detail = noctalia.tr("update.title"), noctalia.tr("update.detail")

  return offer("update", view, title, detail, noctalia.tr("update.button"), function()
    view.handlers.send(if view.room.update == "downloaded" then "up" else "update", view.room.image)
  end)
end

local function firewall(view: views.View): UiNode
  local title, detail = noctalia.tr("firewall.title"), noctalia.tr("reason.firewall")

  return offer("firewall", view, title, detail, noctalia.tr("fix.firewall"), function()
    view.handlers.send("fix", "firewall")
  end)
end

function M.draw(view: views.View): { UiNode }
  local current = view.room
  local children = { stage(view), invitation(view) }

  if current.record and current.record.isBlocked then
    table.insert(children, firewall(view))
  end

  if current.people and style.config().showsPeople then
    table.insert(children, people.draw(current.people, view.width, view.height))
  end

  if current.update then
    table.insert(children, update(view))
  end

  return children
end

return table.freeze(M)
