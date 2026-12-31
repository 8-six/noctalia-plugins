--!strict
-- The page of the browsers: the installed ones, to open clean, and the profiles that are open or were kept.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local profileLines = require("./profiles.luau")
local profiles = require("../lib/profiles.luau")
local rows = require("../ui/rows.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local ROW, NAME = 36, 0.42 -- of the width
local LEAST = 120 -- of the list of the profiles

local M = {}

local function line(key: string, name: string, detail: string, action: string, width: number, onClick: () -> ()): UiNode
  return ui.row({ key = key, minHeight = style.text(ROW), gap = style.SPACE.sm, align = "center" }, {
    label.value(name, { key = "name", maxWidth = width * NAME }),
    label.quiet(detail, { key = "detail", maxWidth = width * (0.7 - NAME) }),
    kit.space(),
    kit.button({ key = "act", text = noctalia.tr(`browsers.{action}`), onClick = onClick }),
  })
end

local function clean(view: views.View): views.Part
  local session, state, width = view.session, view.state, view.width
  local mode = if state.isCapturing then "capture" else "direct"
  local children = {
    kit.title(noctalia.tr("browsers.clean"), width, nil, {
      kit.views(
        "mode",
        {
          { id = "capture", words = noctalia.tr("browsers.capture") },
          { id = "direct", words = noctalia.tr("browsers.direct") },
        },
        mode,
        function(id)
          view.update(function()
            state.isCapturing = id == "capture"
          end)
        end
      ),
    }),
  }

  for _, browser in session.browsers do
    local detail = if browser.isFlatpak then `{browser.version or ""} Flatpak` else browser.version or ""
    table.insert(
      children,
      line(browser.id, browser.name, detail, "open", width, function()
        view.send("open", `{browser.id} {mode}`)
      end)
    )
  end

  if not sessions.has(session, "camoufox") then
    table.insert(
      children,
      line("camoufox", "Camoufox", noctalia.tr("browsers.missing"), "get", width, function()
        view.openTool("camoufox")
      end)
    )
  end

  table.insert(
    children,
    line("terminal", noctalia.tr("browsers.terminal"), noctalia.tr("browsers.captured"), "open", width, function()
      view.send("terminal")
    end)
  )
  table.insert(
    children,
    line("other", noctalia.tr("browsers.other"), "", "choose", width, function()
      view.update(function()
        state.form, state.mistake = profiles.new({}, "custom", state.isCapturing), nil
        state.isNew = true
      end)
    end)
  )

  return { key = "clean", children = children, gap = 0 }
end

-- What can be done with a profile beside what its line has.
local function more(view: views.View, profile: sessions.Profile, onEdit: (string) -> ()): rows.Item
  local state = view.state
  local isSure = state.discarding == profile.id
  local buttons = {
    kit.button({
      key = "cookies",
      text = noctalia.tr("profile.cookies"),
      onClick = function()
        view.update(function()
          state.cookiesOf = profile.id
        end)
      end,
    }),
  }

  if profile.state ~= "open" then
    table.insert(
      buttons,
      kit.button({
        key = "edit",
        text = noctalia.tr("profile.edit"),
        onClick = function()
          onEdit(profile.id)
        end,
      })
    )
    table.insert(
      buttons,
      kit.button({
        key = "discard",
        text = noctalia.tr(if isSure then "profile.sure" else "profile.discard"),
        variant = if isSure then "destructive" else "outline",
        onClick = function()
          view.update(function()
            state.discarding = if isSure then nil else profile.id
          end)

          if isSure then
            view.send("discard", profile.id)
          end
        end,
      })
    )
  end

  return rows.item(`more:{profile.id}`, style.CONTROL.sm + style.SPACE.sm, buttons, false)
end

local function saved(view: views.View, most: number, onEdit: (string) -> ()): views.Part
  local state = view.state
  local items: { rows.Item } = {}

  for _, profile in view.session.profiles do
    local isChosen = state.profile == profile.id

    table.insert(
      items,
      profileLines.item(view, profile, view.width, function()
        view.update(function()
          state.profile, state.discarding = if isChosen then nil else profile.id, nil
        end)
      end)
    )

    if isChosen and profile.state ~= "asking" then
      table.insert(items, more(view, profile, onEdit))
    end
  end

  return {
    key = "profiles",
    children = { kit.title(noctalia.tr("browsers.profiles"), view.width), rows.list("list", view.width, most, items) },
    gap = style.GAP.icon,
  }
end

function M.draw(view: views.View, onEdit: (string) -> ()): { views.Part }
  local first = clean(view)

  if #view.session.profiles == 0 then
    return { first }
  end

  local taken = #first.children * style.text(ROW) + view.between

  return { first, saved(view, math.max(LEAST, view.height - taken - style.text(ROW)), onEdit) }
end

return table.freeze(M)
