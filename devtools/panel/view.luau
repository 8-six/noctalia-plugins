--!strict
-- What the pages of the panels get to draw, and what they can ask for.

local client = require("../lib/client.luau")
local comparison = require("../lib/comparison.luau")
local containers = require("../lib/containers.luau")
local convert = require("../lib/convert.luau")
local flows = require("../lib/flows.luau")
local live = require("../lib/live.luau")
local pretty = require("../lib/pretty.luau")
local profiles = require("../lib/profiles.luau")
local proxies = require("../lib/proxies.luau")
local requests = require("../lib/requests.luau")
local rules = require("../lib/rules.luau")
local sessions = require("../lib/session.luau")

export type Page =
  "capture"
  | "browsers"
  | "requests"
  | "host"
  | "converter"
  | "proxies"
  | "computer"
  | "containers"
  | "tools"
export type Wire = "http" | "socket" | "events" -- of the requests
export type Section = "requests" | "find" | "compare" | "rules" -- of the capture
export type Hand = "left" | "right"
export type Header = { string } -- its name and its value

export type Message = { headers: { Header }, headerLines: { pretty.Line }, lines: { pretty.Line }, note: string? }
-- A captured request, from the file that the addon writes.
export type Detail = {
  number: string,
  method: string,
  url: string,
  body: string, -- of the request
  request: Message,
  response: Message?,
  answered: string, -- the body, to copy it
  facts: string, -- the protocol and the times
  side: comparison.Side,
}
-- Where the text that was looked for is, in one answer.
export type Place = {
  number: string, -- of the flow
  method: string,
  host: string,
  path: string,
  kind: string, -- "json", "page" for data inside a page, "header", "html" or "text"
  place: string, -- the way to it
  value: string,
  around: { pretty.Line },
  page: string, -- that asked for it
  asker: string, -- what of the page did, as Sec-Fetch-Dest has it
  cookies: number,
}
export type Found = { tried: { string }, places: { Place } }
export type Cookie = { host: string, name: string, value: string }
export type Tab = "answer" | "received" | "headers" | "body"

-- A message of WebSocket or SSE that is open.
export type LiveMessage = { number: number, text: string, lines: { pretty.Line }, isCut: boolean, isRead: boolean }

export type Converter = {
  typed: string,
  kind: convert.Kind,
  revision: number, -- for the field, which takes its value once
  steps: { convert.Step },
  areOwn: boolean, -- the user changed the steps, so they stay at another text
  isAdding: boolean,
  qr: string?, -- the file of a code that shows in place of the output
  output: string,
  failed: number?, -- the step that could not read what it got
  lines: { pretty.Line },
  isCut: boolean,
  recipes: { { convert.Step } },
}

export type State = {
  page: Page,
  -- Capture
  section: Section,
  group: flows.Group,
  typed: string,
  number: string?, -- the flow that is open
  detail: Detail?,
  part: "body" | "headers",
  isCopying: boolean,
  wanted: string, -- the text to find
  found: Found?,
  place: number, -- the one of `found` that is shown
  left: string?, -- the numbers of the flows to compare
  right: string?,
  picking: Hand?, -- the side to choose again
  sides: { Detail }?,
  showsSame: boolean,
  rules: { rules.Rule },
  rule: rules.Rule?, -- in the form
  ruleMistake: rules.Mistake?,
  -- Browsers
  isCapturing: boolean, -- for the next clean browser
  form: profiles.Profile?,
  isNew: boolean, -- the profile of the form
  mistake: profiles.Mistake?,
  cookiesOf: string?,
  cookies: { Cookie },
  discarding: string?, -- asked once more
  wire: Wire,
  -- WebSocket and SSE
  live: live.Draft,
  liveRevision: number, -- for the field of the message, which takes its value once
  entries: { live.Entry },
  entryFilter: string,
  message: LiveMessage?,
  isPaused: boolean, -- the list stands still, and the talk goes on
  hasHeaders: boolean, -- their field shows
  -- HTTP client
  book: requests.Book,
  tab: Tab,
  lines: { pretty.Line }, -- of the answer
  received: { pretty.Line }, -- its headers
  isCut: boolean,
  isNaming: boolean,
  isImporting: boolean,
  isEditingEnvironment: boolean,
  isMeasuring: boolean, -- the choice of how many times shows
  confirming: ("send" | "measure")?, -- for what changes something on the other side
  times: number,
  together: number,
  trimmed: { t: number, revision: number }?, -- what the last trim was for, to not show it at another request
  note: string?, -- what the client has to say about the last click
  revision: number, -- a field takes its value once, so a new request needs new fields
  path: string, -- of a file to import, or of a program
  converter: Converter,
  host: string, -- as it was typed
  -- Proxies
  proxies: { proxies.Proxy },
  proxyUsers: { [string]: string }, -- the names of the profiles that use each, by its id
  proxy: string?, -- the id of the one that is open
  proxyForm: proxies.Proxy?,
  proxyMistake: proxies.Mistake?,
  -- Containers
  container: string?, -- the id of the one that is open
  containerGroup: containers.Group,
  containerFilter: string,
  log: { pretty.Line },
  -- This computer
  port: string?, -- the one that is open, as "protocol number pid"
  talker: string?, -- whose addresses are shown
  isEnding: boolean, -- asked once more
  -- Tools
  tool: string?, -- whose ways are shown
}

export type View = {
  session: sessions.Session,
  flows: { flows.Flow },
  state: State,
  width: number,
  height: number,
  send: (op: client.Op, value: string?) -> (),
  update: (change: (state: State) -> ()) -> (), -- and draws again
  show: (page: Page) -> (),
  openTool: (tool: string?) -> (),
}

return table.freeze({})
