--!strict
-- What the user arranged in one panel: the cells of the cards, which of them are gone, and what each has of its own.

local bento = require("../shared/bento.luau")
local columns = require("./columns.luau")

export type Look = { list: string?, meter: string?, chart: string?, color: string?, disk_card: string? }
export type Arrangement = {
  places: bento.Places?, -- nil until something moves
  hidden: { [string]: boolean? },
  looks: { [string]: Look? },
  columns: columns.Choice?, -- of the list, nil until the user changes them
}

local CHOICES: { [string]: { string } } = {
  list = { "heat", "plain", "tree" },
  meter = { "blocks", "bars", "ticks" },
  chart = { "line", "columns" },
  disk_card = { "graph", "summary", "volumes", "space", "speed" },
  color = { "primary", "secondary", "tertiary", "on_surface" },
}

local M = { CHOICES = CHOICES }

local function normalizeLook(raw: any): Look
  local look: { [string]: string? } = {}

  for name, values in CHOICES do
    local value = raw[name]
    look[name] = if table.find(values, value) then value else nil
  end

  return look :: any
end

-- Only what can be drawn, whatever the file says.
function M.normalize(raw: any): Arrangement
  local known: Arrangement = { hidden = {}, looks = {} }

  if type(raw) ~= "table" then
    return known
  end

  known.places = bento.normalize(raw.places)
  known.columns = columns.normalize(raw.columns)

  for id, isHidden in if type(raw.hidden) == "table" then raw.hidden else {} do
    known.hidden[tostring(id)] = isHidden == true or nil
  end

  for id, look in if type(raw.looks) == "table" then raw.looks else {} do
    known.looks[tostring(id)] = if type(look) == "table" then normalizeLook(look) else nil
  end

  return known
end

-- A file per panel, so that two of them never write over each other.
local function pathOf(panelId: string): string?
  local dir = noctalia.pluginDataDir()
  return if dir then `{dir}/layout-{panelId}.json` else nil
end

function M.load(panelId: string): Arrangement
  local path = pathOf(panelId)
  local content = if path then noctalia.readFile(path) else nil

  return M.normalize(if content then noctalia.json.decode(content) else nil)
end

function M.save(panelId: string, arrangement: Arrangement): boolean
  local path, content = pathOf(panelId), noctalia.json.encode(arrangement, true)

  if path == nil or content == nil then
    return false
  end

  local temporary = `{path}.tmp`

  return noctalia.writeFile(temporary, `{content}\n`) and noctalia.renameFile(temporary, path)
end

return table.freeze(M)
