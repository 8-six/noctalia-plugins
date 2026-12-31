--!strict
-- Opens a browser with a profile of the plugin, sees when it closes, and closes it.

local browsers = require("../lib/browsers.luau")
local commands = require("./commands.luau")
local files = require("../lib/files.luau")
local plan = require("../lib/plan.luau")
local profiles = require("../lib/profiles.luau")

export type Trust = { key: string?, proxy: string } -- `key` is nil when nothing is captured

local LOG = "browser.log"
local WATCHED = `{files.PRIVATE}/watched`

-- The browser outlives the shell of the desktop.
local START = [[log=$1; shift; exec setsid -f "$@" >"$log" 2>&1 </dev/null]]
-- Which folders a program has among its arguments. The patterns come from a file, or grep would find itself.
local OPEN = [[grep -oshaF -f "$1" /proc/[0-9]*/cmdline | sort -u; exit 0]]
-- The oldest one is the browser, and the others are its parts.
local CLOSE =
  [[pid=$(grep -lsaF -f "$1" /proc/[0-9]*/cmdline | tr -dc '0-9\n' | sort -n | head -n 1); [ -n "$pid" ] && kill "$pid"]]

local CERTIFICATE = "mitmproxy-ca-cert.pem"
local STORE = `{files.AUTHORITY}/firefox`
local STORE_FILES = { "cert9.db", "key4.db", "pkcs11.txt" }
local TRUST = [[certutil -N -d "sql:$1" --empty-password && certutil -A -d "sql:$1" -n devtools -t C,, -i "$2"]]
local INSTALL = "apk add --quiet nss-tools && "

local M = {}

local function folderOf(id: string): string
  local folder = files.path(files.profile(id))

  if folder == nil then
    commands.fail("browser", "no data folder")
  end

  return folder :: string
end

local function writeWatched(name: string, ids: { string }): string
  local lines: { string } = {}

  for i, id in ids do
    lines[i] = `/{files.profile(id)}/data`
  end

  local path = files.path(name) or ""
  noctalia.writeFile(path, table.concat(lines, "\n") .. "\n")

  return path
end

-- Those of `ids` whose browser runs.
function M.open(ids: { string }): { [string]: boolean? }
  local open: { [string]: boolean? } = {}

  if #ids == 0 then
    return open
  end

  local output = commands.run({ "sh", "-c", OPEN, "sh", writeWatched(WATCHED, ids) }).stdout

  for id in string.gmatch(output, "/profiles/(p%d+)/data") do
    open[id] = true
  end

  return open
end

-- A store of certificates with the authority of the plugin in it, made once and copied into each profile. Firefox reads
-- no other: neither an argument nor a preference can tell it what to trust.
local function store(runner: plan.Runner): string
  local authority, folder = files.path(files.AUTHORITY) or "", files.path(STORE) or ""

  if noctalia.fileExists(`{folder}/{STORE_FILES[1]}`) then
    return folder
  end

  noctalia.mkdirAll(folder)
  local certificate = `{authority}/{CERTIFICATE}`
  local command = { "sh", "-c", TRUST, "sh", folder, certificate }

  if runner.engine then
    -- As root inside, which is the user outside with Podman, to add the package.
    local owner = `{runner.engine.user}:{runner.engine.group}`
    command = {
      runner.engine.name,
      "run",
      "--rm",
      "--security-opt=label=disable",
      `--volume={authority}:{authority}`,
      runner.image :: string,
      "sh",
      "-c",
      INSTALL .. TRUST .. (if runner.engine.name == "docker" then ' && chown "$3" "$1"/*' else ""),
      "sh",
      folder,
      certificate,
      owner,
    }
  elseif runner.path then
    command[3] = string.gsub(TRUST, "certutil", '"$3"')
    command[7] = runner.path
  end

  local result = commands.run(command, 60000)

  if result.exitCode ~= 0 then
    commands.run({ "rm", "-r", "--", folder })
    commands.fail("certificate", commands.lastLine(result.stderr))
  end

  return folder
end

-- `certutil` is asked for only when Firefox is captured. `start` gives the program that opens the browser.
function M.start(
  profile: profiles.Profile,
  trust: Trust,
  start: (folder: string) -> { string },
  certutil: () -> plan.Runner
)
  local folder = folderOf(profile.id)
  local known = browsers.find(profile.browser)
  local family = if known then known.family else browsers.familyOf(profile.binary)
  local data = browsers.data(folder)
  noctalia.mkdirAll(data)
  commands.run({ "chmod", "700", folder })

  local opening: browsers.Opening = {
    folder = folder,
    proxy = trust.proxy,
    key = trust.key,
    language = profile.language,
    flags = profile.flags,
    isContinued = profile.usedAt > 0,
  }

  if family == "firefox" then
    noctalia.writeFile(`{data}/user.js`, browsers.preferences(opening))
  end

  if family == "firefox" and trust.key then
    local from = store(certutil())

    for _, name in STORE_FILES do
      commands.run({ "cp", "--", `{from}/{name}`, `{data}/{name}` })
    end
  end

  local command = { "sh", "-c", START, "sh", `{folder}/{LOG}` }
  local program = start(folder)
  table.move(program, 1, #program, #command + 1, command)
  local arguments = browsers.arguments(family, opening)
  table.move(arguments, 1, #arguments, #command + 1, command)
  local result = commands.run(command)

  if result.exitCode ~= 0 then
    commands.fail("browser", commands.lastLine(result.stderr))
  end
end

-- What the browser said last, for when it does not open.
function M.lastLine(id: string): string
  local content = noctalia.readFile(`{folderOf(id)}/{LOG}`)

  return if content then commands.lastLine(content) else ""
end

function M.close(id: string)
  commands.run({ "sh", "-c", CLOSE, "sh", writeWatched(`{WATCHED}-{id}`, { id }) })
  noctalia.removeFile(files.path(`{WATCHED}-{id}`) or "")
end

function M.discard(id: string)
  local cookies = files.path(files.cookies(id))
  commands.run({ "rm", "-r", "--", folderOf(id) }, 60000)

  if cookies and noctalia.fileExists(cookies) then
    noctalia.removeFile(cookies)
  end
end

return table.freeze(M)
