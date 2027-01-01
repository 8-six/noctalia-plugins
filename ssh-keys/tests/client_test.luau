--!strict

local testing = require("../../.tools/testing.luau")

local client = require("../lib/client.luau")
local sample = require("./sample.luau")

local check = testing.check

local function test(id: string, login: string?, host: string?): client.Test
  return {
    key = id,
    id = id,
    host = host or "github.com",
    target = "",
    state = "ok",
    login = login,
    at = 0,
  }
end

local function twin(one: client.Test, other: client.Test): string?
  local state: client.State = {
    git = "ok",
    book = sample.book(),
    agent = "on",
    visible = {},
    uses = {},
    tests = { one, other },
    profiles = {},
    links = {},
    author = "",
    mail = "",
  }
  local found = client.twin(state, one)

  return if found then found.id else nil
end

check("each has its own name", twin(test("acme", "ana-acme"), test("personal", "ana-dev")), nil)
check("the key of another account", twin(test("acme", "ana-dev"), test("personal", "ana-dev")), "personal")
check("the one with a rule for that name is right", twin(test("personal", "Ana-Dev"), test("acme", "Ana-Dev")), nil)
check("another site", twin(test("acme", "ana-dev"), test("personal", "ana-dev", "git.example")), nil)
check("no names", twin(test("acme"), test("personal")), nil)

testing.finish()
