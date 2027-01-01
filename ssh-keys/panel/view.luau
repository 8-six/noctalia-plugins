--!strict
-- What the pages draw, and what they ask for.

local address = require("../lib/address.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")

export type Page = "address" | "recent" | "choices" | "account"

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

export type Handlers = {
  send: (op: client.Op, value: any) -> (),
  draw: () -> (),
  toggle: (id: string) -> (), -- a card of the wallet
  show: (page: Page) -> (),
  back: () -> (),
  type: (words: string) -> (), -- in the field of the address
  addAddress: (words: string, target: string?) -> (), -- opens its page
  copy: (key: string, words: string) -> (),
  open: (url: string) -> (),
  reveal: (path: string) -> (), -- in the file manager
  filter: (who: string) -> (),
  editAccount: (id: string?, place: address.Address?) -> (),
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
  who: string, -- in the history: "all" or an account
  account: AccountDraft?,
  turn: (id: string, isOpen: boolean) -> number, -- of the arrow of a card, in degrees
  handlers: Handlers,
}

return table.freeze({ ALL = "all" })
