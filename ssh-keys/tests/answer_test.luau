--!strict

local testing = require("../../.tools/testing.luau")

local answer = require("../lib/answer.luau")
local sample = require("./sample.luau")

local check = testing.check

local function said(output: string, exitCode: number): string
  local found = answer.of(output, exitCode)
  return if found.login then `{found.kind} {found.login}` else found.kind
end

check("GitHub", said("Hi ana-dev! You've successfully authenticated, but GitHub does not", 1), "ok ana-dev")
check("Gitea", said("Hi there, ana! You've successfully authenticated with the key named x", 0), "ok ana")
check("GitLab", said("Welcome to GitLab, @ana.souza!", 0), "ok ana.souza")
check("Bitbucket", said("authenticated via ssh key.\nYou can use git. logged in as ana", 0), "ok ana")
check("a server", said("", 0), "ok")
check("a key that it does not know", said("git@github.com: Permission denied (publickey).", 255), "denied")
check(
  "no to 1Password",
  said("sign_and_send_pubkey: signing failed: agent refused operation\nPermission denied", 255),
  "agent"
)
check("a new host", said("Host key verification failed.", 255), "host")
check("no network", said("ssh: Could not resolve hostname x: Name or service not known", 255), "offline")
check("anything else", said("boom", 255), "failed")

local keys = answer.keys(`ssh-ed25519 {sample.BLOB}{string.rep("A", 30)} Acme auth\r\nThe agent has no identities.\n`)
check("one key", #keys, 1)
check("its name has spaces", keys[1].name, "Acme auth")

testing.finish()
