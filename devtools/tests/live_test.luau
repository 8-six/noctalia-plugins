--!strict

local live = require("../lib/live.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

check("a page as the address of a socket", live.address("socket", "https://example.com/a"), "wss://example.com/a")
check("a socket stays", live.address("socket", "ws://example.com"), "ws://example.com")
check("a socket as the address of events", live.address("events", "wss://example.com/a"), "https://example.com/a")

local state, entries = live.new("socket"), {} :: { live.Entry }
check("nothing for the list yet", live.take(state, entries, { open = "" }), false)
check("it is open", state.state, "open")
live.take(state, entries, "not a message")
local first = { isSent = true, t = 5, size = 3, kind = "", text = "a\nb" }
check(
  "messages",
  live.take(state, entries, { messages = { first, { isSent = false, text = "c" } }, skipped = 0 }),
  true
)
check("how many", { state.sent, state.received }, { 1, 1 })
check("a line of the list", live.previews(entries)[1].text, "a b")
check("the whole one stays", entries[1].text, "a\nb")

live.take(state, entries, { messages = { { isSent = false, text = string.rep("é", 400) } }, skipped = 7 })
check("those that were left out count", state.received, 9)
check("no half of a letter", live.previews(entries)[3].text, string.rep("é", 149))

for _ = 1, 400 do
  live.take(state, entries, { messages = { { isSent = false, text = "x" } }, skipped = 0 })
end

check("only the last ones stay", { #entries, entries[250].number }, { 250, 410 })
live.take(state, entries, { closed = "1000 bye" })
check("how it ended", state.closed, "1000 bye")
check("a filter", live.isIn(entries[1], "X"), true)
check("a filter for something else", live.isIn(entries[1], "y"), false)

local draft = live.draft({ message = 4, past = { "a", 5, "b" }, socket = { url = "wss://example.com" } })
check("a broken file", { draft.message, draft.socket.url }, { "", "wss://example.com" })
live.remember(draft, "b")
check("the newest comes first, once", draft.past, { "b", "a" })

testing.finish()
