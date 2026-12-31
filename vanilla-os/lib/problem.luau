--!strict
-- Why a command failed, from what it printed: ABRoot, Flatpak and five package managers have words of their own for the
-- same few causes. They run with LC_ALL=C, or in a container that has no other language.

local progress = require("./progress.luau")

export type Cause =
  "password"
  | "space"
  | "root_space" -- in the partition that ABRoot writes
  | "restart"
  | "busy"
  | "manager" -- of packages, that the plugin does not know
  | "gone" -- the subsystem
  | "trust"
  | "server"
  | "packages"
  | "network"
  | "unknown"

-- `line` is the one that names the cause, or "".
export type Problem = { cause: Cause, line: string }

type Sign = { cause: Cause, words: { string } }

-- The first that is found counts, so what is more precise comes first: a refused certificate also ends a connection.
local SIGNS: { Sign } = {
  { cause = "password", words = { "not authorized", "no authentication agent", "incorrect password" } },
  { cause = "root_space", words = { "part%-future.*no space left", "not enough space in disk" } },
  { cause = "space", words = { "no space left", "not enough disk space", "enough free space", "disk quota" } },
  { cause = "restart", words = { "reboot is required" } },
  {
    cause = "busy",
    words = { "another operation is currently", "could not get lock", "unable to lock", "is locked by" },
  },
  { cause = "manager", words = { "no known package manager" } },
  { cause = "trust", words = { "certificate", "x509", "signature", "gpg", "not trusted", "corrupted package" } },
  {
    cause = "server",
    words = {
      "toomanyrequests",
      "too many requests",
      "manifest unknown",
      "resource is denied",
      "unexpected http status",
      "404 +not found",
      "internal server error",
      "bad gateway",
      "service unavailable",
    },
  },
  {
    cause = "packages",
    words = { "unmet dependencies", "broken packages", "dpkg was interrupted", "conflict", "unresolvable" },
  },
  {
    cause = "network",
    words = {
      "connect to",
      "connection failed",
      "connection re[fs]",
      "no such host",
      "resolve",
      "unreachable",
      "time[d ]*out",
      "dial tcp",
      "unexpected eof",
      "unavailable repositories",
      "failed retrieving",
    },
  },
}

local M = {}

-- The line without what only says that it is an error.
local function words(line: string): string
  local rest = string.gsub(line, "^%d+%-%d+%-%d+ %d+ [%d:]+: ", "")
  rest = string.gsub(rest, "^%S+:err%([%d.]+%):%s*", "")

  for _, mark in { "^%s*ERROR%s+", "^%s*[Ee]rror:%s*", "^%s*ERROR:%s*", "^E:%s*", "^W:%s*", "^>>>%s*", "^%s+" } do
    rest = string.gsub(rest, mark, "")
  end

  return rest
end

function M.new(cause: Cause): Problem
  return { cause = cause, line = "" }
end

function M.of(output: string): Problem
  local lines = progress.clean(output)
  local errors: { string } = {}

  -- The other lines have names of packages, which can be any word.
  for _, line in lines do
    if progress.isError(line) then
      table.insert(errors, line)
    end
  end

  for _, sign in SIGNS do
    for _, line in errors do
      for _, pattern in sign.words do
        if string.find(string.lower(line), pattern) then
          return { cause = sign.cause, line = words(line) }
        end
      end
    end
  end

  return { cause = "unknown", line = words(errors[#errors] or lines[#lines] or "") }
end

return table.freeze(M)
