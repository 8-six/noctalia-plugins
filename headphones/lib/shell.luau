--!strict
-- Text for the shell that `noctalia.runStream` starts. It takes no list, unlike `runAsync`.

local M = {}

-- One word for sh, whatever is in it.
function M.quote(word: string): string
  return `'{string.gsub(word, "'", [['\'']])}'`
end

function M.words(command: { string }): string
  local words: { string } = {}

  for i, word in command do
    words[i] = M.quote(word)
  end

  return table.concat(words, " ")
end

-- A command whose output only keeps the lines that match. The host has room for 64 events that wait, and loses the rest.
function M.filter(command: string, pattern: string): string
  return `{command} | grep --line-buffered --text --extended-regexp {M.quote(pattern)}`
end

return table.freeze(M)
