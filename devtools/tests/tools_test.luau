--!strict

local plan = require("../lib/plan.luau")
local testing = require("../../.tools/testing.luau")
local tools = require("../lib/tools.luau")

local check = testing.check

local function found(changed: { [string]: any }): tools.Found
  return { commands = changed.commands or {}, images = changed.images or {}, downloads = changed.downloads or {} }
end

local mitmproxy = tools.find("mitmproxy") :: tools.Tool
local impersonate = tools.find("curl-impersonate") :: tools.Tool

local all = found({
  commands = { mitmweb = "/usr/bin/mitmweb" },
  images = { ["mitmproxy/mitmproxy:12.3"] = true },
  downloads = { mitmproxy = "/d/mitmweb" },
})

check("the system comes first", tools.state(mitmproxy, all, nil, nil).way, "system")
check(
  "a container comes before a download",
  tools.state(
    mitmproxy,
    found({
      images = all.images,
      downloads = all.downloads,
    }),
    nil,
    nil
  ).way,
  "container"
)
check("the choice of the user counts", tools.state(mitmproxy, all, "download", nil).way, "download")
check(
  "a choice that is gone does not",
  tools.state(mitmproxy, found({ commands = all.commands }), "download", nil).way,
  "system"
)
check("with nothing there is no way", tools.state(mitmproxy, found({}), nil, nil).way, nil)
check("Docker leaves out names", tools.shortImage("docker.io/library/alpine:3"), "alpine:3")

local releases = {
  {
    assets = {
      {
        name = "libcurl-impersonate-v1.2.0.x86_64-linux-gnu.tar.gz",
        digest = "sha256:aa",
        browser_download_url = "lib",
      },
      { name = "curl-impersonate-v1.2.0.aarch64-linux-gnu.tar.gz", digest = "sha256:bb", browser_download_url = "arm" },
      { name = "curl-impersonate-v1.2.0.x86_64-linux-gnu.tar.gz", browser_download_url = "no digest" },
    },
  },
  {
    assets = {
      {
        name = "curl-impersonate-v1.1.0.x86_64-linux-gnu.tar.gz",
        digest = "sha256:cc",
        browser_download_url = "old",
        size = 9,
      },
    },
  },
}
check("the file for this processor, and only with a hash", tools.asset(impersonate, releases, "x86_64"), {
  url = "old",
  digest = "cc",
  size = 9,
})
check("no file for another processor", tools.asset(impersonate, releases, "riscv64"), nil)
check("an error of GitHub is no file", tools.asset(impersonate, { message = "rate limit" }, "x86_64"), nil)

check(
  "the newest of each browser",
  tools.targets({
    "curl_chrome99",
    "curl_chrome146",
    "curl_chrome131_android",
    "curl_firefox147",
    "curl",
    "curl_safari260",
  }),
  { "chrome146", "firefox147", "safari260" }
)
check(
  "the package manager that is there",
  tools.install(tools.find("certutil") :: tools.Tool, function(name)
    return name == "dnf"
  end),
  "sudo dnf install nss-tools"
)

local CAPTURE: plan.Capture =
  { data = "/d", private = "/d/private", authority = "/d/authority", plugin = "/p", port = 18800, trusted = "" }

local function has(command: { string }, word: string): boolean
  return table.find(command, word) ~= nil
end

local straight = plan.capture({ path = "/usr/bin/mitmweb" }, CAPTURE)
check("a program of the system runs straight", straight[1], "/usr/bin/mitmweb")
check("it listens on this computer only", has(straight, "--mode=regular@127.0.0.1:18801"), true)

local boxed = plan.capture(
  { image = "docker.io/mitmproxy/mitmproxy:12.3", engine = { name = "docker", user = "1000", group = "100" } },
  CAPTURE
)
check("the container is of the user", has(boxed, "--user=1000:100"), true)
check("the container has a name to remove it by", has(boxed, "--name=noctalia-devtools"), true)
check(
  "the options come after the image",
  (table.find(boxed, "--web-port=18800") :: number) > table.find(boxed, "docker.io/mitmproxy/mitmproxy:12.3") :: number,
  true
)

testing.finish()
