--!strict

local testing = require("../../.tools/testing.luau")
local words = require("../lib/words.luau")

local check = testing.check

check("spaces separate words", words.split("  a  b\tc\n"), { "a", "b", "c" })
check("quotes keep spaces", words.split([['a b' "c d"]]), { "a b", "c d" })
check("parts that touch are one word", words.split([[--lang='pt BR'x]]), { "--lang=pt BRx" })
check("single quotes keep a backslash", words.split([['a\n']]), { [[a\n]] })
check("double quotes escape a quote", words.split([["say \"hi\""]]), { [[say "hi"]] })
check("a dollar before a quote reads escapes", words.split([[$'a\nb\u0041\'']]), { "a\nbA'" })
check("a line goes on after a backslash", words.split("curl \\\n -H x"), { "curl", "-H", "x" })
check("an empty word counts", words.split("a ''"), { "a", "" })
check("a dollar alone is text", words.split("cost$5"), { "cost$5" })

testing.finish()
