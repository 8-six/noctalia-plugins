--!strict
-- Accounts and servers for the tests.

local book = require("../lib/book.luau")

local BLOB = "AAAAC3NzaC1lZDI1NTE5AAAAI"

local function key(name: string)
  return { kind = "ssh-ed25519", blob = `{BLOB}{name}`, name = `{name} key` }
end

return table.freeze({
  BLOB = BLOB,

  book = function(): book.Book
    return book.normalize({
      keys = { key("one"), key("two"), key("three"), key("lab") },
      accounts = {
        {
          id = "personal",
          name = "Personal",
          author = "Ana",
          mail = "ana@example.com",
          key = `{BLOB}one`,
          signs = "same",
          places = { { host = "github.com", path = "ana-dev" }, { host = "github.com", path = "acme/fork" } },
        },
        {
          id = "acme",
          name = "Acme",
          author = 'Ana "Work" Souza',
          mail = "ana@acme.example",
          key = `{BLOB}two`,
          signs = `{BLOB}three`,
          places = { { host = "github.com", path = "Acme" }, { host = "git.acme.example", path = "", port = 2222 } },
        },
      },
      servers = {
        { id = "lab", hosts = { "*.lab.example", "!old.lab.example", "10.0.*" }, user = "deploy", key = `{BLOB}lab` },
        { id = "web", hosts = { "web1.lab.example" }, user = "root", port = 2200, key = `{BLOB}lab` },
      },
    })
  end,
})
