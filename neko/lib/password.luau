--!strict
-- Passwords for the settings that were left empty.

local LETTERS = "abcdefghijkmnpqrstuvwxyz23456789" -- 32 that nobody confuses, so every byte is fair
local GROUPS, SIZE = 4, 4

local M = { BYTES = GROUPS * SIZE }

-- `bytes` are random numbers from 0 to 255.
function M.of(bytes: { number }): string
  local letters: { string } = {}

  for i = 1, M.BYTES do
    local position = bytes[i] % #LETTERS + 1

    if i > 1 and i % SIZE == 1 then
      table.insert(letters, "-")
    end

    table.insert(letters, string.sub(LETTERS, position, position))
  end

  return table.concat(letters)
end

return table.freeze(M)
