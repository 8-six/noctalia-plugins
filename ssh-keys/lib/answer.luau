--!strict
-- What a server said to a key.

export type Kind = "ok" | "denied" | "host" | "offline" | "agent" | "failed"
export type Answer = { kind: Kind, login: string? }

-- GitHub, Gitea and Forgejo, GitLab, and Bitbucket.
local GREETINGS = {
  "Hi there, ([^!]+)!",
  "Hi ([^!]+)! You've successfully",
  "Welcome to GitLab, @([^!]+)!",
  "logged in as ([%w_%-%.]+)",
}

local PROBLEMS: { { words: string, kind: Kind } } = {
  { words = "host key verification failed", kind = "host" },
  { words = "agent refused", kind = "agent" },
  { words = "communication with agent failed", kind = "agent" },
  { words = "permission denied", kind = "denied" },
  { words = "could not resolve", kind = "offline" },
  { words = "timed out", kind = "offline" },
  { words = "connection refused", kind = "offline" },
  { words = "no route to host", kind = "offline" },
  { words = "unreachable", kind = "offline" },
  { words = "connection closed", kind = "offline" },
}

local M = {}

function M.of(output: string, exitCode: number): Answer
  for _, greeting in GREETINGS do
    local login = string.match(output, greeting)

    if login then
      return { kind = "ok", login = login }
    end
  end

  if exitCode == 0 then
    return { kind = "ok" }
  end

  local small = string.lower(output)

  for _, problem in PROBLEMS do
    if string.find(small, problem.words, 1, true) then
      return { kind = problem.kind }
    end
  end

  return { kind = "failed" }
end

-- The lines of `ssh-add -L`.
function M.keys(output: string): { { kind: string, blob: string, name: string } }
  local keys: { { kind: string, blob: string, name: string } } = {}

  for line in string.gmatch(output, "[^\r\n]+") do
    local kind, blob, name = string.match(line, "^([%w@%.%-]+) ([%w+/=]+) ?(.*)$")

    if kind and blob and #blob > 40 then
      table.insert(keys, { kind = kind, blob = blob, name = name or "" })
    end
  end

  return keys
end

return table.freeze(M)
