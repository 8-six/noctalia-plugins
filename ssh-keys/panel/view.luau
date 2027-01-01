--!strict
-- What the pages draw, and what they ask for.

local address = require("../lib/address.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")

export type Page = "find" | "recent" | "tests" | "choices" | "account" | "server"

-- A record while it is edited. `serial` tells its fields from those of the one before.
export type AccountDraft = {
  serial: number,
  account: book.Account,
  isNew: boolean,
  place: string, -- typed, and not in the list yet
  placeProblem: boolean,
  cleared: number, -- how often that field was emptied
  isChecked: boolean, -- shows what is missing
  isLeaving: boolean, -- asked to remove it, and not confirmed yet
}

export type ServerDraft = {
  serial: number,
  server: book.Server,
  isNew: boolean,
  hosts: string,
  port: string,
  isChecked: boolean,
  isLeaving: boolean,
}

export type Handlers = {
  send: (op: client.Op, value: any) -> (),
  draw: () -> (),
  toggle: (id: string) -> (), -- a card of the wallet
  show: (page: Page) -> (),
  back: () -> (),
  type: (words: string) -> (), -- in the field of the address
  search: (words: string, target: string?) -> (), -- opens its page
  copy: (key: string, words: string) -> (),
  open: (url: string) -> (),
  filter: (who: string) -> (),
  test: (kind: string?, id: string?) -> (),
  editAccount: (id: string?, place: address.Address?) -> (),
  editServer: (id: string?, host: string?) -> (),
}

export type View = {
  state: client.State,
  width: number,
  inside: number, -- of a card
  opened: string?, -- a card of the wallet
  copied: string?, -- the key of what was copied last
  query: string,
  queryKey: string, -- of the field, new when its words come from elsewhere
  scope: number?, -- how many names of the path a new rule takes
  target: string?, -- the account of a new rule
  who: string, -- in the history: "all", "servers" or an account
  account: AccountDraft?,
  server: ServerDraft?,
  handlers: Handlers,
}

return table.freeze({ SERVERS = "servers", ALL = "all" })
