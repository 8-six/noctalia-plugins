--!strict

local testing = require("../../.tools/testing.luau")

local problem = require("../lib/problem.luau")

local check = testing.check

-- The lines are from the commands themselves.
local OUTPUTS: { [string]: problem.Cause } = {
  ["Error executing command as another user: Not authorized\n\nThis incident has been reported."] = "password",
  ["\27[30;101m  ERROR  \27[0m \27[91mwrite /part-future/usr/lib/a.so: no space left on device\27[0m"] = "root_space",
  ["Error: Failed to update org.gimp.GIMP: Not enough disk space to complete this operation"] = "space",
  ["E: You don't have enough free space in /var/cache/apt/archives/."] = "space",
  ["  ERROR   another operation finished successfully, a reboot is required"] = "restart",
  ["E: Could not get lock /var/lib/dpkg/lock-frontend. It is held by process 41 (apt)"] = "busy",
  ["no known package manager"] = "manager",
  ['error: libfoo: signature from "A <a@b.c>" is unknown trust'] = "trust",
  ["  ERROR   reading manifest main in ghcr.io/vanilla-os/desktop: manifest unknown"] = "server",
  ["  ERROR   pinging container registry ghcr.io: dial tcp: lookup ghcr.io: no such host"] = "network",
  ["error: failed to synchronize all databases (failed to retrieve some files)\n" .. "error: failed retrieving file 'core.db' from a.b : Could not connect to server"] = "network",
  ["E: Unmet dependencies. Try 'apt --fix-broken install' with no packages"] = "packages",
  ["Setting up ca-certificates (20230311) ...\nSetting up gpgv (2.2) ...\nKilled"] = "unknown",
}

for output, cause in OUTPUTS do
  check(`the cause of {string.sub(output, 1, 40)}`, problem.of(output).cause, cause)
end

check("only the reason", problem.of("\27[91m  ERROR   no space left\27[0m\nmore").line, "no space left")
check(
  "from ABRoot's log",
  problem.of("2026-12-31 12 01:48:25: ABSystem.RunOperation:err(4.200000):write /part-future/a: no space left").line,
  "write /part-future/a: no space left"
)
check("nothing printed", problem.of(""), { cause = "unknown", line = "" })
testing.finish()
