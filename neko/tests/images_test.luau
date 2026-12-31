--!strict

local images = require("../lib/images.luau")
local testing = require("../../.tools/testing.luau")

local function names(wanted: { string }, chosen: string): string
  local found: { string } = {}

  for i, image in images.first(wanted, chosen) do
    found[i] = image.id
  end

  return table.concat(found, " ")
end

local MOST_USED = "firefox google-chrome chromium brave microsoft-edge vivaldi opera"

testing.check("without a choice, the most used", names({}, "firefox"), `{MOST_USED} tor-browser`)
testing.check("the chosen one takes the last place", names({}, "vlc"), `{MOST_USED} vlc`)
testing.check("in the order of the user", names({ "kde", "firefox" }, "kde"), "kde firefox")
testing.check("by the short name, and once", names({ "chrome", "google-chrome" }, "chrome"), "google-chrome")
testing.check("a short list grows by the chosen one", names({ "kde" }, "firefox"), "kde firefox")
testing.check("names of nothing give the most used", names({ "netscape" }, "firefox"), `{MOST_USED} tor-browser`)

testing.finish()
