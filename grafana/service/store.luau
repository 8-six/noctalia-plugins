--!strict
-- config.json: connections, cards and layout, in noctalia.pluginDataDir(). Secrets never go here.
-- Writes are atomic: config.json.tmp, then a rename.

local bento = require("../shared/bento.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Config = types.Config

type Loaded = {
  config: Config,
  warning: string?,
  isReadOnly: boolean, -- writing would lose something we could not read
}

local VERSION = 1
local FILE = "config.json"
local MAX_COLUMNS, DEFAULT_COLUMNS, DEFAULT_WIDE_COLUMNS = 4, 2, 3
local NO_DATA_DIR = "the plugin data folder is not available"

local M = {}

function M.defaults(): Config
  return { version = VERSION, connections = {}, cards = {}, layout = { columns = DEFAULT_COLUMNS, order = {} } }
end

local function path(): string?
  local dir = noctalia.pluginDataDir()
  return if dir then `{dir}/{FILE}` else nil
end

function M.save(config: Config): (boolean, string?)
  local target = path()

  if target == nil then
    return false, NO_DATA_DIR
  end

  local text, encodeErr = noctalia.json.encode(config, true)

  if text == nil then
    return false, encodeErr
  end

  local temporary = `{target}.tmp`
  local written, writeErr = noctalia.writeFile(temporary, `{text}\n`)

  if not written then
    return false, writeErr
  end

  local renamed, renameErr = noctalia.renameFile(temporary, target)

  if not renamed then
    noctalia.removeFile(temporary)
  end

  return renamed, renameErr
end

-- Items that are tables with a unique text id.
local function withIds(list: any): { any }
  local items, seen = {}, {}

  for _, item in util.asTable(list) do
    local id = util.asText(util.asTable(item).id)

    if id and not seen[id] then
      seen[id] = true
      table.insert(items, item)
    end
  end

  return items
end

-- Fills what older versions left out, so the rest of the code can rely on the types.
local function normalizeCard(raw: any): types.Card
  local source = util.asTable(raw.source)
  local upstream = util.asTable(source.upstream)
  local spec = util.asTable(upstream.spec)
  spec.type = util.asText(spec.type) or "timeseries"
  spec.rawType = util.asText(spec.rawType) or spec.type
  spec.title = util.asText(spec.title) or ""
  spec.targets = util.asTable(spec.targets)
  spec.overrides = util.asTable(spec.overrides)
  spec.transformations = tonumber(spec.transformations) or 0
  upstream.spec = spec
  upstream.vars = util.asTable(upstream.vars)
  source.upstream = upstream
  source.kind = util.asText(source.kind) or "query"
  raw.source = source
  raw.connection = util.asText(raw.connection) or ""
  raw.size = if type(raw.size) == "table" then raw.size else nil
  raw.bodyHeight = tonumber(raw.bodyHeight)
  raw.look = if type(raw.look) == "table" then raw.look else nil

  return raw
end

-- Known ids in their saved order, then the cards the order forgot.
local function normalizeOrder(cards: { types.Card }, saved: any): { string }
  local pending: { [string]: boolean } = {}

  for _, card in cards do
    pending[card.id] = true
  end

  local order: { string } = {}

  for _, id in util.asTable(saved) do
    if pending[id] then
      pending[id] = nil
      table.insert(order, id)
    end
  end

  for _, card in cards do
    if pending[card.id] then
      table.insert(order, card.id)
    end
  end

  return order
end

local function columnCount(value: any, fallback: number): number
  return math.clamp(math.floor(tonumber(value) or fallback), 1, MAX_COLUMNS)
end

local function normalize(raw: any): Config
  local cards: { types.Card } = {}

  for i, card in withIds(raw.cards) do
    cards[i] = normalizeCard(card)
  end

  local layout = util.asTable(raw.layout)

  return {
    version = VERSION,
    connections = withIds(raw.connections),
    cards = cards,
    layout = {
      columns = columnCount(layout.columns, DEFAULT_COLUMNS),
      wideColumns = columnCount(layout.wideColumns, DEFAULT_WIDE_COLUMNS),
      order = normalizeOrder(cards, layout.order),
      places = bento.normalize(layout.places),
      widePlaces = bento.normalize(layout.widePlaces),
    },
  }
end

local function blank(warning: string?, isReadOnly: boolean): Loaded
  return { config = M.defaults(), warning = warning, isReadOnly = isReadOnly }
end

function M.load(): Loaded
  local source = path()

  if source == nil then
    return blank(NO_DATA_DIR, true)
  end

  if not noctalia.fileExists(source) then
    return blank(nil, false)
  end

  local text, readErr = noctalia.readFile(source)

  if text == nil then
    return blank(`could not read config.json: {readErr}`, true)
  end

  local raw = noctalia.json.decode(text)
  local version = if type(raw) == "table" then raw.version or 0 else nil

  if type(version) ~= "number" then
    -- Keep the broken file aside and start again: nothing is lost.
    local aside = `{source}.bad-{os.time()}`
    local moved, moveErr = noctalia.renameFile(source, aside)

    if not moved then
      return blank(`config.json is invalid and could not be moved: {moveErr}`, true)
    end

    return blank(`config.json was invalid; it is now {aside}`, false)
  end

  if version > VERSION then
    local warning = `config.json is from a newer plugin (version {version}); it will not be changed`
    return { config = normalize(raw), warning = warning, isReadOnly = true }
  end

  return { config = normalize(raw), isReadOnly = false }
end

return table.freeze(M)
