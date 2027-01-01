--!strict

local testing = require("../../.tools/testing.luau")

local answer = require("../lib/answer.luau")
local sample = require("./sample.luau")
local uses = require("../lib/uses.luau")

local check = testing.check
local shown = sample.book()

local function line(...: string): string
  return table.concat({ ... }, "\t")
end

local log = table.concat({
  "broken",
  line("100", "account", "gone", "push", "git@gone.github.com.noctalia", "'x/y.git'"),
  line("110", "account", "acme", "fetch", "git@acme.github.com.noctalia", "'acme/app.git'"),
  line("111", "account", "acme", "fetch", "git@acme.github.com.noctalia", "'acme/app.git'"),
  line("120", "account", "acme", "commit", "git@github.com:acme/app.git", "app"),
  line("130", "account", "acme", "tag", "", "folder"),
  line("140", "server", "lab", "connect", "deploy@db.lab.example", ""),
  line("150", "none", "-", "fetch", "git@github.com", "'other/site.git'"),
  line("160", "none", "-", "fetch", "git@github.com", "'ana-dev/new.git'"),
  "",
}, "\n")
local read = uses.read(log, shown, 50)

check("the newest first, one for two alike, and none of an account that is gone", #read, 5)
check("a remote without a rule", read[1], {
  at = 150,
  kind = "none",
  id = "-",
  what = "fetch",
  name = "other/site",
  remote = "git@github.com:other/site",
})
check("a server", read[2].name, "db.lab.example")
check("a folder without a remote", read[3].name, "folder")
check("a commit has the name of the remote", read[4].name, "acme/app")
check("the later of two alike", read[5].at, 111)
check("of an account", #uses.of(read, "account", "acme"), 3)
check("of all servers", #uses.of(read, "server"), 1)
check("no more than wanted", #uses.read(log, shown, 2), 2)
check("a short file stays", uses.shortened("a\nb\n", 2), nil)
check("a long one keeps its end", uses.shortened("a\nb\nc\nd\ne\n", 2), "d\ne\n")

local function said(output: string, code: number): string
  local found = answer.of(output, code)

  return `{found.kind}:{found.login or ""}`
end

check("GitHub", said("Hi ana-dev! You've successfully authenticated, but", 1), "ok:ana-dev")
check("GitLab", said("Welcome to GitLab, @ana.souza!", 0), "ok:ana.souza")
check("Forgejo", said("Hi there, ana! You've successfully authenticated with the key", 0), "ok:ana")
check("a server that only lets in", said("", 0), "ok:")
check("a key that it does not know", said("git@github.com: Permission denied (publickey).", 255), "denied:")
check("a refusal of 1Password", said("sign_and_send_pubkey: agent refused operation\nPermission denied", 255), "agent:")
check("a new host", said("Host key verification failed.", 255), "host:")
check("anything else", said("odd", 255), "failed:")
check("no keys", #answer.keys("The agent has no identities.\n"), 0)
check("a key and its name", answer.keys(`ssh-ed25519 {string.rep("A", 68)} Acme auth\n`)[1].name, "Acme auth")

testing.finish()
