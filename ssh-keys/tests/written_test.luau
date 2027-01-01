--!strict

local testing = require("../../.tools/testing.luau")

local sample = require("./sample.luau")
local written = require("../lib/written.luau")

local check = testing.check
local PATHS = { folder = "/home/ana/keys", socket = "/home/ana/.1password/agent.sock" }

local function has(content: string, words: string): boolean
  return string.find(content, words, 1, true) ~= nil
end

local shown = sample.book()
local files = written.files(shown, PATHS)
local git, ssh = files["git/config"], files["ssh/config"]

check("an organization ends with a slash", has(git, 'insteadOf = "git@github.com:ana-dev/"'), true)
check("so a longer name is not it", has(git, 'insteadOf = "git@github.com:ana-dev"'), false)
check("a repository ends with .git", has(git, 'insteadOf = "https://github.com/acme/fork.git"'), true)
check("its bare name only counts inside of it", has(git, 'insteadOf = "https://github.com/acme/fork"'), false)
check("which is there", has(files["git/personal"], 'insteadOf = "https://github.com/acme/fork"'), true)
check("both spellings", has(git, '"git@github.com:acme/"') and has(git, '"git@github.com:Acme/"'), true)
check("quotes in a name", has(files["git/acme"], [[name = "Ana \"Work\" Souza"]]), true)
check("the key that signs", has(files["git/acme"], `key::ssh-ed25519 {sample.BLOB}three`), true)
check("nobody is blocked at first", has(git, "useConfigOnly"), false)
check("a server before its pattern", string.match(ssh, "Host (web1.*)Host %*%.lab") ~= nil, true)
check("the key of an account", files["keys/acme.pub"], `ssh-ed25519 {sample.BLOB}two two key\n`)

shown.choices.policy = "block"
shown.choices.rewritesHttps = false
shown.choices.recordsUses = false
shown.accounts[1].signs = "none"
files = written.files(shown, PATHS)

check("a commit without a rule is blocked", has(files["git/config"], "useConfigOnly = true"), true)
check("web addresses stay", has(files["git/config"], 'insteadOf = "https:'), false)
check("nothing is recorded", has(files["ssh/config"], "Match"), false)
check("an account that does not sign", has(files["git/personal"], "gpgSign = false"), true)
check("has no key for it", has(files["git/personal"], "signingKey"), false)

local LINE, INCLUDE = 'Include "/home/ana/keys/ssh/config"', '[include] path = "/home/ana/keys/git/config"'
local old = "# mine\nHost a\n  User b\n"
local new = written.linked("ssh", old, PATHS.folder)

check("ssh has the line first", new, `{LINE}\n{old}`)
check("only once", written.linked("ssh", new, PATHS.folder), new)
check("it counts there", written.isLinked("ssh", `# mine\n\n{new}`, PATHS.folder), true)
check("it does not count inside a host", written.isLinked("ssh", `Host a\n{LINE}\n`, PATHS.folder), false)
check("taken out, the file is as it was", written.unlinked("ssh", new, PATHS.folder), old)
check("git has it last", written.linked("git", "[user]\n\tname = A", PATHS.folder), `[user]\n\tname = A\n{INCLUDE}\n`)
check("a name after it would win", written.isLinked("git", `{INCLUDE}\n[user]\n\tname = A\n`, PATHS.folder), false)
check("so it goes back to the end", written.linked("git", `{INCLUDE}\n[user]\n`, PATHS.folder), `[user]\n{INCLUDE}\n`)
check("a new file", written.linked("git", "", PATHS.folder), `{INCLUDE}\n`)
check("a folder with a quote", written.isUsable({ folder = "/home/a'b", socket = "/x" }), false)
check("a folder with a space", written.isUsable({ folder = "/home/a b", socket = "/x" }), true)

testing.finish()
