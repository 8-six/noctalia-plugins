--!strict
-- What the keeper can do with headphones whose controls are connected. Every function that waits may throw a reason of
-- service/link.luau.

local headset = require("../lib/headset.luau")

export type Session = {
  state: headset.State,
  isOpen: () -> boolean,
  restarts: () -> { string }, -- the settings that make them restart now
  isDue: () -> boolean, -- whether the headphones want something
  attend: () -> (),
  refresh: () -> (),
  apply: (key: string, value: any) -> (),
  close: () -> (),
}

return {}
