--!strict

local testing = require("../../.tools/testing.luau")

local address = require("../lib/address.luau")

local check = testing.check

local function text(words: string): string?
  local found = address.parse(words)

  return if found then address.text(found) else nil
end

check("a remote of ssh", text("git@github.com:acme/app.git"), "github.com/acme/app")
check("a web address", text("https://github.com/acme/app"), "github.com/acme/app")
check("a page of a repository", text("https://github.com/acme/app/issues/12?q=a#b"), "github.com/acme/app")
check("a page of GitLab", text("https://gitlab.com/a/b/c/-/tree/main"), "gitlab.com/a/b/c")
check("a token in a web address is left out", text("https://ana:secret@github.com/acme/app.git"), "github.com/acme/app")
check("a port of ssh", text("ssh://git@git.acme.example:2222/acme/app"), "git.acme.example:2222/acme/app")
check("a port of the web is not one of ssh", text("https://git.acme.example:8443/acme"), "git.acme.example/acme")
check("an organization by its address", text("github.com/acme/"), "github.com/acme")
check("an organization by its name", text("acme"), "github.com/acme")
check("a repository by its name", text("acme/app"), "github.com/acme/app")
check("a host", text("Git.Acme.Example"), "git.acme.example")
check("a host with a port", text("git.acme.example:2222"), "git.acme.example:2222")
check("the letters of a path stay", text("github.com/Acme"), "github.com/Acme")
check("a server with its user", (address.parse("deploy@web1.lab.example") :: any).user, "deploy")
check("nothing", text("  "), nil)
check("a pattern is no address", text("github.com/ac*me"), nil)
check("a line break is no address", text("github.com/acme\n[user]"), nil)
check("quotes are no address", text('github.com/"acme'), nil)
check("an option is no host", text("-oProxyCommand=x"), nil)
check("a path that leaves the host", text("github.com/../x"), nil)
check("a port that is none", text("ssh://git@a.example:99999/x"), nil)
check("what git clone takes", address.remote(address.parse("acme/app") :: any), "git@github.com:acme/app.git")

testing.finish()
