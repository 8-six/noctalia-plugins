--!strict
-- What the pages of the panels get to draw, and what they can ask for.

local client = require("../lib/client.luau")
local flows = require("../lib/flows.luau")
local pretty = require("../lib/pretty.luau")
local profiles = require("../lib/profiles.luau")
local requests = require("../lib/requests.luau")
local sessions = require("../lib/session.luau")

export type Page = "capture" | "browsers" | "requests" | "tools"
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
}
export type Cookie = { host: string, name: string, value: string }
export type Tab = "answer" | "received" | "headers" | "body"

export type State = {
  page: Page,
  -- Captura
  group: flows.Group,
  typed: string,
  number: string?, -- the flow that is open
  detail: Detail?,
  part: "body" | "headers",
  isCopying: boolean,
  -- Browsers
  isCapturing: boolean, -- for the next clean browser
  form: profiles.Profile?,
  isNew: boolean, -- the profile of the form
  mistake: profiles.Mistake?,
  cookiesOf: string?,
  cookies: { Cookie },
  discarding: string?, -- asked once more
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
  note: string?, -- what the client has to say about the last click
  revision: number, -- a field takes its value once, so a new request needs new fields
  path: string, -- of a file to import, or of a program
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
