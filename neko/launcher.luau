--!strict
-- [[launcher_provider]] "neko": opens a room with a browser, and what there is to do with an open one.

local client = require("./lib/client.luau")
local images = require("./lib/images.luau")
local invitation = require("./lib/invitation.luau")
local room = require("./lib/room.luau")
local text = require("./ui/text.luau")

type Action = { id: string, title: string, subtitle: string, glyph: string }

local STATUS = "status"
local UP = "^up (.+)$"
local FIRST_SCORE, STEP = 100, 0.01

local function browserActions(current: room.Room): { Action }
  local isOpen = current.state == "on"
  local name = if isOpen then "change" else "open"
  local list: { Action } = {}
  local chosen: any = noctalia.getConfig("browsers")

  for _, image in images.first(if type(chosen) == "table" then chosen else {}, current.image) do
    if not (isOpen and image.id == current.image) then
      local title = noctalia.tr(`launcher.{name}`, { browser = image.name })
      table.insert(list, { id = `up {image.id}`, title = title, subtitle = "", glyph = image.glyph })
    end
  end

  return list
end

-- In the order they have without a search.
local function actionsOf(current: room.Room): { Action }
  if current.work or current.state == "missing" or current.state == "starting" then
    return {}
  end

  local list: { Action } = {}

  if current.state == "on" then
    table.insert(list, { id = "open", title = noctalia.tr("launcher.enter"), subtitle = "", glyph = "external-link" })

    if current.record and current.record.shared then
      local subtitle = noctalia.tr("invite.detail")
      table.insert(list, { id = "copy", title = noctalia.tr("launcher.invite"), subtitle = subtitle, glyph = "send" })
    end

    table.insert(list, { id = "down", title = noctalia.tr("launcher.close"), subtitle = "", glyph = "power" })
  end

  local browsers = browserActions(current)

  return table.move(browsers, 1, #browsers, #list + 1, list)
end

function onQuery(typed: string)
  local current = client.room() or room.empty("starting")
  local wanted = noctalia.string.trim(typed)
  local results: { LauncherResult } = {}

  if wanted == "" then
    results[1] = {
      id = STATUS,
      title = text.state(current),
      subtitle = if current.state == "on" then `{text.image(current.image)} · {text.detail(current)}` else "",
      glyph = "cat",
      score = FIRST_SCORE + 1,
    }
  end

  for position, action in actionsOf(current) do
    local score = if wanted == "" then FIRST_SCORE - position * STEP else noctalia.fuzzyScore(wanted, action.title)

    if score then
      table.insert(results, {
        id = action.id,
        title = action.title,
        subtitle = action.subtitle,
        glyph = action.glyph,
        score = score,
      })
    end
  end

  launcher.setResults(typed, results)
end

-- Whoever is watching would lose the room, so the panel asks.
local function isAlone(): boolean
  local current = client.room()

  return current == nil or #(current.people or {}) == 0
end

function onActivate(id: string)
  local image = string.match(id, UP)
  local current = client.room()

  if id == "open" then
    client.send("open")
  elseif id == "copy" and current then
    invitation.copy("invitation", current)
  elseif id == "down" and isAlone() then
    client.send("down")
  elseif image and isAlone() then
    client.send("up", image)
    client.openPanel()
  else
    client.openPanel()
  end
end
