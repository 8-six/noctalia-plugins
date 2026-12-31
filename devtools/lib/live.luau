--!strict
-- A talk with a server that sends messages, over WebSocket or as server-sent events, from the lines of bridge/talk.py.

local requests = require("./requests.luau")

export type Kind = "socket" | "events"
export type Entry = {
  number: number,
  isSent: boolean,
  t: number, -- in milliseconds
  size: number,
  kind: string, -- "binary", the name of an event, or ""
  text: string,
  isCut: boolean,
}
-- What the others may see. The messages are in files.
export type State = {
  state: "off" | "connecting" | "open",
  kind: Kind,
  received: number,
  sent: number,
  startedAt: number?,
  problem: string?,
  closed: string?, -- the code and the reason, once the other side ended it
  shown: number?, -- the message in files.MESSAGE
  t: number, -- of the last change of the files
}
-- What the panel keeps in files.LIVE. `past` has the messages that were sent, the newest first.
export type Draft = { socket: requests.Request, events: requests.Request, message: string, past: { string } }

local MOST_ENTRIES, MOST_PAST = 250, 20 -- the host draws 256 rows in a list
local PREVIEW = 300

local M = {}

function M.new(kind: Kind): State
  return { state = "off", kind = kind, received = 0, sent = 0, t = 0 }
end

function M.draft(value: any): Draft
  local source: any = if type(value) == "table" then value else {}
  local past: { string } = {}

  for _, message in if type(source.past) == "table" then source.past else {} do
    if type(message) == "string" and #past < MOST_PAST then
      table.insert(past, message)
    end
  end

  return {
    socket = requests.book({ draft = source.socket }).draft,
    events = requests.book({ draft = source.events }).draft,
    message = if type(source.message) == "string" then source.message else "",
    past = past,
  }
end

function M.remember(draft: Draft, message: string)
  local position = table.find(draft.past, message)

  if position then
    table.remove(draft.past, position)
  end

  table.insert(draft.past, 1, message)
  draft.past[MOST_PAST + 1] = nil
end

-- The address with the scheme that the kind has, since a page shows either.
function M.address(kind: Kind, url: string): string
  local web, socket = string.match(url, "^http(s?://.*)$"), string.match(url, "^ws(s?://.*)$")

  if kind == "socket" and web then
    return `ws{web}`
  end

  return if kind == "events" and socket then `http{socket}` else url
end

local function add(state: State, entries: { Entry }, said: any)
  state.received += tonumber(said.skipped) or 0

  for _, message in said.messages do
    local isSent = message.isSent == true
    state.sent += if isSent then 1 else 0
    state.received += if isSent then 0 else 1
    table.insert(entries, {
      number = state.sent + state.received,
      isSent = isSent,
      t = tonumber(message.t) or 0,
      size = tonumber(message.size) or 0,
      kind = tostring(message.kind or ""),
      text = tostring(message.text or ""),
      isCut = message.isCut == true,
    })
  end

  if #entries > MOST_ENTRIES then
    table.move(entries, #entries - MOST_ENTRIES + 1, #entries, 1)

    for i = #entries, MOST_ENTRIES + 1, -1 do
      entries[i] = nil
    end
  end
end

-- Takes one line in. Returns whether the messages changed.
function M.take(state: State, entries: { Entry }, said: any): boolean
  if type(said) ~= "table" then
    return false
  elseif type(said.messages) == "table" then
    add(state, entries, said)
    return true
  elseif said.open then
    state.state = "open"
  elseif said.problem then
    state.problem = tostring(said.problem)
  elseif said.closed then
    state.closed = tostring(said.closed)
  end

  return false
end

-- The beginning of a text, which does not end in the middle of a letter.
function M.head(text: string, most: number): string
  return if #text > most then (string.gsub(string.sub(text, 1, most), "[\192-\255]?[\128-\191]*$", "")) else text
end

-- For the list: the beginning of each, in one line.
function M.previews(entries: { Entry }): { Entry }
  local list: { Entry } = {}

  for i, entry in entries do
    local preview = table.clone(entry)
    preview.text = string.gsub(M.head(entry.text, PREVIEW), "%c+", " ")
    list[i] = preview
  end

  return list
end

function M.isIn(entry: Entry, filter: string): boolean
  return filter == "" or string.find(string.lower(`{entry.kind} {entry.text}`), string.lower(filter), 1, true) ~= nil
end

return table.freeze(M)
