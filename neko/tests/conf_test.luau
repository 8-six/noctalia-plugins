--!strict

local testing = require("../../.tools/testing.luau")

local conf = require("../lib/conf.luau")

local FILES: { [string]: string? } = {
  ["/c/neko.conf"] = "# image kde\nimage chrome\ninclude secret.conf\nuser_password  a b \nhttp_port 8080\n",
  ["/c/secret.conf"] = "admin_password xyz\r\nuser_password old\ninclude /c/loop.conf\n",
  ["/c/loop.conf"] = "include /c/loop.conf\n",
}

local function read(path: string): string?
  return FILES[path]
end

local found = conf.read("/c/neko.conf", read)
testing.check("a comment is no option", found.image, "chrome")
testing.check("an include is next to its file", found.adminPassword, "xyz")
testing.check("the last one counts, spaces inside included", found.userPassword, "a b")
testing.check("a missing file has nothing", conf.read("/none", read), {})

testing.check("a folder of the user", conf.folder("/data", "/home/x/.config"), "/data/neko")
testing.check("a relative one is ignored", conf.folder("data", "/home/x/.config"), "/home/x/.config/neko")
testing.check("none is the usual one", conf.folder(nil, "/home/x/.config"), "/home/x/.config/neko")

testing.finish()
