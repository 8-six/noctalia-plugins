--!strict
-- Text for the shell that `noctalia.runStream` starts. It takes no list, unlike `runAsync`.

local M = {}

-- One word for sh, whatever is in it.
function M.quote(word: string): string
  return `'{string.gsub(word, "'", [['\'']])}'`
end

-- The command, then a line with its exit code: nothing else tells that a stream ended.
function M.stream(command: { string }): string
  local words: { string } = {}

  for i, word in command do
    words[i] = M.quote(word)
  end

  return table.concat(words, " ") .. [[ 2>&1; printf '{"exit":%d}\n' "$?"]]
end

return table.freeze(M)
