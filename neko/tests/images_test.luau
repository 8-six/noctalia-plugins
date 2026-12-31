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

local function named(reference: string): string
  local image, usesNvidia = images.ofReference(reference)

  return `{if image then image.id else "none"} {usesNvidia}`
end

local PLACE = "ghcr.io/m1k1o/neko"

testing.check("an image has its browser", named(`{PLACE}/microsoft-edge:3`), "microsoft-edge false")
testing.check("one for NVIDIA has it too", named(`{PLACE}/nvidia-firefox:3`), "firefox true")
testing.check("another version is not ours", named(`{PLACE}/firefox:2.9`), "none false")
testing.check("nor is another place", named("ghcrxio/m1k1o/neko/firefox:3"), "none false")

testing.finish()
