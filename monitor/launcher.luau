--!strict
-- [[launcher_provider]] "mon": the state of the computer and its apps. Activating one opens its details in the panel.

local client = require("./lib/client.luau")
local format = require("./lib/format.luau")
local keys = require("./lib/keys.luau")
local memory = require("./lib/memory.luau")
local mirror = require("./shared/mirror.luau")
local rows = require("./lib/rows.luau")
local sample = require("./lib/sample.luau")

type Card = { id: string, glyph: string, detail: string }

local CARD, APP = "card:", "app:"
local CARD_SCORE, APP_SCORE, STEP = 100, 50, 0.01
local MOST_APPS = 8

local typed = ""

local function cardsOf(current: sample.Sample): { Card }
  local use, celsius = format.percent(current.processor.use), current.processor.celsius
  local used = memory.share(current.memory.usedBytes, current.memory.totalBytes)
  local list: { Card } = {
    {
      id = "processor",
      glyph = "cpu",
      detail = if celsius then `{use} · {format.degrees(celsius)}` else use,
    },
    { id = "memory", glyph = "stack-2", detail = format.percent(used) },
    {
      id = "network",
      glyph = "network",
      detail = `↓ {format.rate(current.network.received)} · ↑ {format.rate(current.network.sent)}`,
    },
  }
  local graphics, mount = current.graphics, current.disks.mounts[1]

  if graphics then
    local detail = if graphics.use then format.percent(graphics.use) else format.UNKNOWN
    table.insert(list, { id = "graphics", glyph = "device-desktop", detail = detail })
  end

  if mount then
    local share = format.percent(memory.share(mount.usedBytes, mount.totalBytes))
    table.insert(list, { id = "disks", glyph = "database", detail = `{mount.path} · {share}` })
  end

  return list
end

local function addCards(results: { LauncherResult }, wanted: string)
  local snapshot = client.snapshot()
  local current = if snapshot then snapshot.sample else nil

  for position, card in if current then cardsOf(current) else {} do
    local title = noctalia.tr(card.id)
    local score = if wanted == "" then CARD_SCORE - position * STEP else noctalia.fuzzyScore(wanted, title)

    if score then
      table.insert(results, {
        id = `{CARD}{card.id}`,
        title = title,
        subtitle = card.detail,
        glyph = card.glyph,
        score = score,
      })
    end
  end
end

-- The busiest ones without a search, and with one those that have it in any text of theirs, as in the filter of the panel.
local function addApps(results: { LauncherResult }, wanted: string)
  local found: { [string]: boolean? } = {}
  local icons = client.icons()
  local processes = client.processes()
  local count = 0

  for _, row in rows.matching(rows.byProcess(processes), wanted) do
    found[row.app] = true
  end

  for _, row in rows.sorted(rows.byApp(processes), "cpu", true) do
    if not found[row.app] then
      continue
    end

    count += 1
    local icon = icons[row.app]
    local parts = { format.percent(row.cpu, 1), format.bytes(row.memory) }

    if #row.processes > 1 then
      table.insert(parts, noctalia.trp("process_count", #row.processes))
    end

    table.insert(results, {
      id = `{APP}{row.id}`,
      title = row.name,
      subtitle = table.concat(parts, " · "),
      icon = icon,
      glyph = if icon then nil else "app-window",
      score = APP_SCORE - count * STEP,
    })

    if count == MOST_APPS then
      return
    end
  end
end

local function answer()
  local results: { LauncherResult } = {}
  local wanted = noctalia.string.trim(typed)
  addCards(results, wanted)
  addApps(results, wanted)
  launcher.setResults(typed, results)
end

function onQuery(query: string)
  typed = query
  client.askProcesses()
  answer()
end

function onActivate(id: string)
  local card = string.match(id, `^{CARD}(.+)$`)
  local app = string.match(id, `^{APP}(.+)$`)
  client.show({ card = card, app = app })
end

-- The list of processes comes after the first answer.
mirror.watch(keys.PROCESSES, answer)
