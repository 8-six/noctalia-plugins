--!strict

local digest = require("../lib/digest.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

check("md5 of nothing", digest.md5(""), "d41d8cd98f00b204e9800998ecf8427e")
check("md5", digest.md5("abc"), "900150983cd24fb0d6963f7d28e17f72")
check("sha1 of nothing", digest.sha1(""), "da39a3ee5e6b4b0d3255bfef95601890afd80709")
check("sha1", digest.sha1("abc"), "a9993e364706816aba3e25717850c26c9cd0d89d")
check("sha256 of nothing", digest.sha256(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
check("sha256", digest.sha256("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

-- The length has to go into a block of its own.
local long = string.rep("a", 119)
check("md5 over two blocks", digest.md5(long), "8a7bd0732ed6a28ce75f6dabc90e1613")
check("sha1 over two blocks", digest.sha1(long), "ee971065aaa017e0632a8ca6c77bb3bf8b1dfc56")
check("sha256 over two blocks", digest.sha256(long), "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb")

testing.finish()
