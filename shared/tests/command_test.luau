--!strict

local testing = require("../../.tools/testing.luau")

local commands = require("../command.luau")

local check = testing.check

check("a path with a space is one word", commands.quote("/home/a b/x"), "'/home/a b/x'")
check("a quote does not end the word", commands.quote("it's $(id)"), [['it'\''s $(id)']])
check("a list is a command", commands.words({ "/a b/c", "run" }), "'/a b/c' 'run'")
check(
  "only some lines",
  commands.filter("x 2>&1", "^a|b"),
  "x 2>&1 | grep --line-buffered --text --extended-regexp '^a|b'"
)

testing.finish()
