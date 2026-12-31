--!strict
-- The page of the browsers: a clean one with a click, and the profiles that are open, were kept or were cut off.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local profiles = require("../lib/profiles.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

type Tile = { key: string, glyph: string, name: string, detail: string, onClick: () -> () }

local TILES, COLUMNS = 4, 2 -- beside each other
local GLYPH = 20
local GLYPHS: { [string]: string } =
  { chromium = "brand-chrome", chrome = "brand-chrome", firefox = "brand-firefox", edge = "brand-edge" }
local COLORS: { [string]: string } =
  { open = "tertiary", asking = "primary", interrupted = "secondary", closed = "on_surface_variant" }

local M = {}

local function glyphOf(browser: string): string
  return GLYPHS[browser] or "browser"
end

-- One that just closed: it goes unless somebody wants it.
local function question(view: views.View, profile: sessions.Profile, width: number): UiNode
  return style.card(`asking{profile.id}`, {
    kit.row("words", {
      ui.glyph({ key = "glyph", name = "help-circle", size = GLYPH, color = "primary" }),
      label.value(noctalia.tr("asking.title", { name = profile.name }), {
        key = "name",
        fontWeight = "semibold",
        maxWidth = width * 0.3,
      }),
      label.quiet(noctalia.tr("asking.detail"), { key = "detail", maxWidth = width * 0.3 }),
      kit.space(),
      kit.button({
        key = "discard",
        text = noctalia.tr("asking.discard"),
        onClick = function()
          view.send("discard", profile.id)
        end,
      }),
      kit.button({
        key = "keep",
        text = noctalia.tr("asking.keep"),
        variant = "primary",
        onClick = function()
          view.send("keep", profile.id)
        end,
      }),
    }),
  })
end

local function tile(own: Tile, width: number): UiNode
  local room = style.inside(width)
  local node = style.card(own.key, {
    ui.row({ key = "top", align = "center" }, {
      ui.glyph({ key = "glyph", name = own.glyph, size = GLYPH, color = "primary" }),
      kit.space(),
      ui.glyph({ key = "go", name = "player-play", color = "on_surface_variant" }),
    }),
    label.value(own.name, { key = "name", fontWeight = "semibold", maxWidth = room }),
    label.quiet(own.detail, { key = "detail", maxWidth = room }),
  }, style.GAP.icon)
  node.props.minWidth, node.props.flexGrow, node.props.onClick = width, 1, own.onClick

  return lit.on(`tile:{own.key}`, node, style.cardLit())
end

local function tiles(view: views.View): { Tile }
  local list: { Tile } = {}
  local mode = if view.state.isCapturing then "capture" else "direct"

  for _, browser in view.session.browsers do
    table.insert(list, {
      key = browser.id,
      glyph = glyphOf(browser.id),
      name = browser.name,
      detail = if browser.isFlatpak
        then `{browser.version} · Flatpak`
        else noctalia.tr(if browser.id == "camoufox" then "browsers.downloaded" else "browsers.system"),
      onClick = function()
        view.send("open", `{browser.id} {mode}`)
      end,
    })
  end

  if not sessions.has(view.session, "camoufox") then
    table.insert(list, {
      key = "camoufox",
      glyph = "download",
      name = "Camoufox",
      detail = noctalia.tr("browsers.missing"),
      onClick = function()
        view.openTool("camoufox")
      end,
    })
  end

  table.insert(list, {
    key = "other",
    glyph = "plus",
    name = noctalia.tr("browsers.other"),
    detail = noctalia.tr("browsers.other_detail"),
    onClick = function()
      view.update(function(state)
        state.form, state.mistake = profiles.new({}, "custom", state.isCapturing), nil
        state.isNew = true
      end)
    end,
  })

  return list
end

-- Children in rows, each as wide as the others. What is missing in the last row keeps its place.
local function grid(key: string, children: { UiNode }, columns: number, width: number): UiNode
  local rows: { UiNode } = {}

  for first = 1, #children, columns do
    local row = table.move(children, first, math.min(#children, first + columns - 1), 1, {})

    for i = #row + 1, columns do
      row[i] = ui.row({ key = `empty{i}`, minWidth = width, flexGrow = 1 })
    end

    table.insert(rows, ui.row({ key = `row{first}`, gap = style.GAP.block, align = "start" }, row))
  end

  return ui.column({ key = key, gap = style.GAP.block, align = "stretch" }, rows)
end

local function mode(view: views.View, key: string, isCapturing: boolean): UiNode
  return kit.choice(key, noctalia.tr(`browsers.{key}`), view.state.isCapturing == isCapturing, function()
    view.update(function(state)
      state.isCapturing = isCapturing
    end)
  end)
end

-- With `isShort`, only the icon shows, and the words in its tooltip.
type Action = { key: string, glyph: string?, variant: any, isShort: boolean?, onClick: () -> () }

local function actionsOf(view: views.View, profile: sessions.Profile, onEdit: (string) -> ()): { Action }
  local id = profile.id
  local cookies: Action = {
    key = "cookies",
    glyph = "cookie",
    onClick = function()
      view.update(function(state)
        state.cookiesOf = id
      end)
    end,
  } :: any

  if profile.state == "open" then
    return {
      cookies,
      {
        key = "close",
        glyph = "x",
        variant = "outline",
        onClick = function()
          view.send("close", id)
        end,
      },
    }
  elseif view.state.discarding == id then
    return {
      {
        key = "sure",
        variant = "destructive",
        onClick = function()
          view.update(function(state)
            state.discarding = nil
          end)
          view.send("discard", id)
        end,
      },
      {
        key = "cancel",
        variant = "ghost",
        onClick = function()
          view.update(function(state)
            state.discarding = nil
          end)
        end,
      },
    }
  end

  return {
    {
      key = "continue",
      glyph = "player-play",
      variant = if profile.state == "interrupted" then "primary" else "outline",
      onClick = function()
        view.send("resume", id)
      end,
    },
    cookies,
    {
      key = "edit",
      glyph = "pencil",
      variant = "outline",
      isShort = true,
      onClick = function()
        onEdit(id)
      end,
    },
    {
      key = "discard",
      glyph = "trash",
      variant = "outline",
      isShort = true,
      onClick = function()
        view.update(function(state)
          state.discarding = id
        end)
      end,
    },
  }
end

local function profileCard(view: views.View, profile: sessions.Profile, width: number, onEdit: (string) -> ()): UiNode
  local room = style.inside(width)
  local buttons: { UiNode } = {}

  for i, action in actionsOf(view, profile, onEdit) do
    buttons[i] = kit.button({
      key = action.key,
      glyph = action.glyph,
      text = if action.isShort then nil else noctalia.tr(`profile.{action.key}`),
      tooltip = if action.isShort then noctalia.tr(`profile.{action.key}`) else nil,
      variant = action.variant,
      onClick = action.onClick,
    })
  end

  local state = if profile.state == "closed"
    then text.since(profile.usedAt)
    else noctalia.tr(`profile.state.{profile.state}`)
  local card = style.card(profile.id, {
    ui.row({ key = "top", gap = style.GAP.block, align = "center" }, {
      ui.glyph({ key = "glyph", name = glyphOf(profile.browser), size = GLYPH, color = COLORS[profile.state] }),
      ui.column({ key = "words", gap = style.GAP.mark, align = "start" }, {
        label.value(profile.name, { key = "name", fontWeight = "semibold", maxWidth = room * 0.54 }),
        label.quiet(text.profile(profile), { key = "detail", maxWidth = room * 0.54 }),
      }),
      kit.space(),
      label.quiet(state, { key = "state", color = COLORS[profile.state], maxWidth = room * 0.28 }),
    }),
    kit.row("actions", buttons),
  })
  card.props.minWidth, card.props.flexGrow = width, 1

  return card
end

function M.draw(view: views.View, onEdit: (string) -> ()): UiNode
  local width = kit.scrolled(view.width)
  local children: { UiNode } = {}
  local cards: { UiNode } = {}
  local half = (width - (COLUMNS - 1) * style.GAP.block) // COLUMNS
  local quarter = (width - (TILES - 1) * style.GAP.block) // TILES

  for _, profile in view.session.profiles do
    if profile.state == "asking" then
      table.insert(children, question(view, profile, width))
    else
      table.insert(cards, profileCard(view, profile, half, onEdit))
    end
  end

  local clean: { UiNode } = {}

  for i, own in tiles(view) do
    clean[i] = tile(own, quarter)
  end

  table.insert(
    children,
    ui.column({ key = "clean", align = "stretch" }, {
      title.draw(noctalia.tr("browsers.clean"), {
        ui.row({ key = "mode" }, { mode(view, "capture", true), mode(view, "direct", false) }),
        kit.button({
          key = "terminal",
          glyph = "terminal-2",
          text = noctalia.tr("browsers.terminal"),
          tooltip = noctalia.tr("browsers.terminal_detail"),
          onClick = function()
            view.send("terminal")
          end,
        }),
      }),
    })
  )
  table.insert(children, grid("tiles", clean, TILES, quarter))

  if #cards > 0 then
    table.insert(children, title.draw(noctalia.tr("browsers.profiles")))
    table.insert(children, grid("profiles", cards, COLUMNS, half))
  end

  return kit.scroll("browsers", view.width, view.height, style.GAP.block, children)
end

return table.freeze(M)
