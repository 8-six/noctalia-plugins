--!strict

local testing = require("../../.tools/testing.luau")

local files = require("../lib/files.luau")

local check = testing.check

check("the name of a file", files.name("/home/ana/a b.txt"), "a b.txt")
check("the name of a folder with a slash", files.name("/home/ana/"), "ana")
check("the folder above", files.parent("/home/ana"), "/home")
check("the folder above the first one", files.parent("/home"), "/")
check("a path in a folder", files.join("/home", "ana"), "/home/ana")
check("a path in the root", files.join("/", "home"), "/home")

local settings = '# comment\nXDG_DESKTOP_DIR="$HOME/Desktop"\nXDG_DOWNLOAD_DIR="$HOME/Transferências"\n'
check("the downloads in the home", files.downloads(settings, "/home/ana"), "/home/ana/Transferências")
check("a home with a percent sign", files.downloads(settings, "/home/50%"), "/home/50%/Transferências")
check("the downloads elsewhere", files.downloads('XDG_DOWNLOAD_DIR="/data/in"', "/home/ana"), "/data/in")
check("no downloads that are only a comment", files.downloads('#XDG_DOWNLOAD_DIR="/x"', "/home/ana"), nil)

testing.finish()
