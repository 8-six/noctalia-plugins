--!strict

local testing = require("../../.tools/testing.luau")

local shell = require("../lib/shell.luau")

local check = testing.check

check("a path with a space is one word", shell.quote("/home/a b/x"), "'/home/a b/x'")
check("a quote does not end the word", shell.quote("it's $(id)"), [['it'\''s $(id)']])
check(
  "the exit code comes last",
  shell.stream({ "/a b/headphonesd", "run" }),
  [['/a b/headphonesd' 'run' 2>&1; printf '{"exit":%d}\n' "$?"]]
)

testing.finish()
