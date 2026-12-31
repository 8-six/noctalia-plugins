--!strict
-- The programs that the plugin runs, and the ways to have each: on the system, in a container, or downloaded into the
-- plugin's own folder.

local sessions = require("./session.luau")

export type File = { url: string, digest: string, size: number }
export type Tool = {
  id: string,
  command: string,
  image: string?, -- of the container, with a fixed version
  files: { [string]: File }?, -- by processor
  release: { repository: string, asset: string }?, -- on GitHub; `asset` is a pattern with the processor in %s
  binaries: { string }, -- what the file is called once unpacked
  packages: { [string]: string }?, -- by package manager
  isOptional: boolean, -- the page that uses it works without it
}

-- What a look at this computer finds.
export type Found = {
  commands: { [string]: string }, -- the path by the name
  images: { [string]: boolean? },
  downloads: { [string]: string }, -- the path by the id of the tool
}

local ORDER: { sessions.Way } = { "path", "system", "container", "download" }

-- With the hashes that were worked out from the files of mitmproxy.org.
local MITMPROXY = "https://downloads.mitmproxy.org/12.3.2/mitmproxy-12.3.2-linux"

local TOOLS: { Tool } = {
  {
    id = "mitmproxy",
    command = "mitmweb",
    image = "docker.io/mitmproxy/mitmproxy:12.3",
    files = {
      x86_64 = {
        url = `{MITMPROXY}-x86_64.tar.gz`,
        digest = "76d44fbaaf15eeedad04477e768de6e13053ce03ca137be9676c1a90d80e4042",
        size = 101544532,
      },
      aarch64 = {
        url = `{MITMPROXY}-aarch64.tar.gz`,
        digest = "5fb889f1366628d15ebbdfd713a82548fa76a2e94cc4e64dcb41b76dea1148a3",
        size = 94306222,
      },
    },
    binaries = { "mitmweb" },
    packages = { apt = "mitmproxy", dnf = "mitmproxy", pacman = "mitmproxy" },
    isOptional = false,
  },
  {
    id = "curl",
    command = "curl",
    binaries = { "curl" },
    packages = { apt = "curl", dnf = "curl", pacman = "curl" },
    isOptional = false,
  },
  {
    id = "curl-impersonate",
    command = "curl-impersonate",
    image = "docker.io/lexiforest/curl-impersonate:alpine",
    release = {
      repository = "lexiforest/curl-impersonate",
      asset = "^curl%%-impersonate%%-v[%%w%%.]+%%.%s%%-linux%%-gnu%%.tar%%.gz$",
    },
    binaries = { "curl-impersonate" },
    isOptional = true,
  },
  {
    id = "python",
    command = "python3",
    image = "docker.io/library/python:3-alpine",
    binaries = { "python3" },
    packages = { apt = "python3", dnf = "python3", pacman = "python" },
    isOptional = true,
  },
  {
    id = "iproute2",
    command = "ss",
    binaries = { "ss" },
    packages = { apt = "iproute2", dnf = "iproute", pacman = "iproute2" },
    isOptional = true,
  },
  {
    id = "certutil",
    command = "certutil",
    image = "docker.io/library/alpine:3",
    binaries = { "certutil" },
    packages = { apt = "libnss3-tools", dnf = "nss-tools", pacman = "nss" },
    isOptional = true,
  },
  {
    id = "camoufox",
    command = "camoufox",
    release = { repository = "daijro/camoufox", asset = "^camoufox%%-.+%%-lin%%.%s%%.zip$" },
    binaries = { "camoufox-bin", "camoufox" },
    isOptional = true,
  },
}

local MANAGERS = { "apt", "dnf", "pacman" }
local INSTALL: { [string]: string } = { apt = "sudo apt install", dnf = "sudo dnf install", pacman = "sudo pacman -S" }

local M = { ALL = table.freeze(TOOLS) }

function M.find(id: string?): Tool?
  for _, tool in TOOLS do
    if tool.id == id then
      return tool
    end
  end

  return nil
end

function M.canDownload(tool: Tool): boolean
  return tool.files ~= nil or tool.release ~= nil
end

-- Docker leaves out the names that Podman wants in full.
function M.shortImage(image: string): string
  return (string.gsub(string.gsub(image, "^docker%.io/", ""), "^library/", ""))
end

local function isReady(tool: Tool, way: sessions.Way, found: Found, path: string?): boolean
  if way == "path" then
    return path ~= nil and path ~= ""
  elseif way == "system" then
    return found.commands[tool.command] ~= nil
  elseif way == "container" then
    return tool.image ~= nil and found.images[M.shortImage(tool.image)] == true
  end

  return found.downloads[tool.id] ~= nil
end

-- `wanted` is the way the user chose, which counts for as long as it is there.
function M.state(tool: Tool, found: Found, wanted: string?, path: string?): sessions.Tool
  local ready: { sessions.Way } = {}

  for _, way in ORDER do
    if isReady(tool, way, found, path) then
      table.insert(ready, way)
    end
  end

  local chosen = table.find(ready, wanted :: any)

  return { way = if chosen then ready[chosen] else ready[1], ready = ready, path = path }
end

-- The file of a release for this processor, from the list that GitHub answers. Only one with a hash.
function M.asset(tool: Tool, releases: any, processor: string): File?
  local release = tool.release

  if release == nil or type(releases) ~= "table" then
    return nil
  end

  local pattern = string.format(release.asset, string.gsub(processor, "%-", "%%-"))

  for _, entry in releases do
    for _, asset in if type(entry.assets) == "table" then entry.assets else {} do
      local digest = string.match(tostring(asset.digest), "^sha256:(%x+)$")

      if digest and string.find(tostring(asset.name), pattern) then
        return { url = tostring(asset.browser_download_url), digest = digest, size = tonumber(asset.size) or 0 }
      end
    end
  end

  return nil
end

-- The command that installs it with the package manager of this computer, or nil.
function M.install(tool: Tool, hasCommand: (string) -> boolean): string?
  for _, manager in MANAGERS do
    local package = if tool.packages then tool.packages[manager] else nil

    if package and hasCommand(manager) then
      return `{INSTALL[manager]} {package}`
    end
  end

  return nil
end

-- What curl-impersonate can look like, the newest version of each browser, from the names of its scripts.
function M.targets(names: { string }): { string }
  local newest: { [string]: number } = {}

  for _, name in names do
    local browser, version = string.match(name, "^curl_(%l+)(%d+)$")
    local number = tonumber(version)

    if browser and number and number > (newest[browser] or 0) then
      newest[browser] = number
    end
  end

  local targets: { string } = {}

  for browser, version in newest do
    table.insert(targets, `{browser}{version}`)
  end

  table.sort(targets)

  return targets
end

return table.freeze(M)
