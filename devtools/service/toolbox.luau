--!strict
-- Finds the programs, downloads the missing ones into the plugin's folder, and says how to run each.

local browsers = require("../lib/browsers.luau")
local commands = require("./commands.luau")
local containers = require("../lib/containers.luau")
local files = require("../lib/files.luau")
local flow = require("../shared/flow.luau")
local plan = require("../lib/plan.luau")
local sessions = require("../lib/session.luau")
local storage = require("../shared/storage.luau")
local tools = require("../lib/tools.luau")

export type Report = (work: sessions.Work) -> ()

local GITHUB = "https://api.github.com/repos/%s/releases?per_page=5"
local VERSION_MS = 10000
local KILOBYTE, MEGABYTE = 1024, 1e6

-- Prints what there is, one thing per line: a program with its path, an engine with its images, a Flatpak, a download.
local LOOK = [[folder=$1; shift
echo "machine $(uname -m) $(id -u) $(id -g)"
for name in "$@"; do path=$(command -v "$name") && echo "command $name $path"; done
for engine in podman docker; do
  images=$("$engine" images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null) || continue
  echo "engine $engine"; printf '%s\n' "$images" | sed 's/^/image /'; break
done
command -v flatpak >/dev/null && flatpak list --app --columns=application,version 2>/dev/null | sed 's/^/flatpak /'
for path in "$folder"/*/.path; do [ -f "$path" ] && echo "download $(basename "$(dirname "$path")") $(cat "$path")"; done
for path in $(command -v curl-impersonate) "$folder"/curl-impersonate/curl-impersonate; do
  ls "$(dirname "$path")" 2>/dev/null | sed -n 's/^curl_/target curl_/p'
done
exit 0]]

-- Tells the size of the file while curl works. The hash is checked before anything is unpacked.
local DOWNLOAD = [[set -e; tool=$1 url=$2 digest=$3; shift 3; new="$tool.new"; file="$new/file"
rm -rf "$new"; mkdir -p "$new/content"; trap 'kill $job 2>/dev/null; rm -rf "$new"; exit 1' TERM
curl --fail --location --silent --show-error --proto '=https' --output "$file" "$url" & job=$!
while kill -0 $job 2>/dev/null; do [ -f "$file" ] && echo "size $(stat -c %s "$file")"; sleep 0.5; done
wait $job; echo "step check"
echo "$digest  $file" | sha256sum --check --status || { rm -rf "$new"; echo "digest"; exit 9; }
echo "step unpack"
case $url in *.zip) unzip -q "$file" -d "$new/content" ;; *) tar -xzf "$file" -C "$new/content" ;; esac
rm "$file"
for name in "$@"; do found=$(find "$new/content" -type f -name "$name" | head -n 1); [ -n "$found" ] && break; done
[ -n "$found" ] || { rm -rf "$new"; echo "$1 is not in the file"; exit 8; }
chmod +x "$found"; rm -rf "$tool"; mv "$new/content" "$tool"; rm -rf "$new"
printf '%s' "$tool${found#"$new/content"}" >"$tool/.path"]]
local BAD_DIGEST = 9

local found: tools.Found = { commands = {}, images = {}, downloads = {} }
local flatpaks: { [string]: string } = {}
local engine: plan.Engine? = nil
local machine = { processor = "", user = "", group = "" }
local job = commands.job()

local M = {}

local function names(): { string }
  local list: { string } = {}

  for _, tool in tools.ALL do
    table.insert(list, tool.command)
  end

  for _, browser in browsers.ALL do
    table.move(browser.commands, 1, #browser.commands, #list + 1, list)
  end

  return list
end

local READERS: { [string]: (string, { string }) -> () } = {
  machine = function(rest)
    local processor, user, group = string.match(rest, "^(%S+) (%d+) (%d+)$")
    machine = { processor = processor or "", user = user or "", group = group or "" }
  end,
  command = function(rest)
    local name, path = string.match(rest, "^(%S+) (.+)$")
    found.commands[name or ""] = path
  end,
  engine = function(rest)
    engine = { name = rest, user = machine.user, group = machine.group }
  end,
  image = function(rest)
    found.images[containers.shortImage(rest)] = true
  end,
  flatpak = function(rest)
    local id, version = string.match(rest, "^(%S+)%s*(%S*)")
    flatpaks[id or ""] = version
  end,
  download = function(rest)
    local id, path = string.match(rest, "^(%S+) (.+)$")
    found.downloads[id or ""] = path
  end,
  target = function(rest, targets)
    table.insert(targets, rest)
  end,
}

local function commandOf(browser: browsers.Browser): string?
  for _, name in browser.commands do
    if found.commands[name] then
      return found.commands[name]
    end
  end

  return if browser.id == "camoufox" then found.downloads.camoufox else nil
end

local function browsersFound(): { sessions.Browser }
  local list: { sessions.Browser } = {}

  for _, browser in browsers.ALL do
    local flatpak = browser.flatpak

    if commandOf(browser) then
      table.insert(list, { id = browser.id, name = browser.name, isFlatpak = false })
    elseif flatpak and flatpaks[flatpak] then
      table.insert(list, { id = browser.id, name = browser.name, version = flatpaks[flatpak], isFlatpak = true })
    end
  end

  return list
end

local function choices(): { ways: { [string]: any }, paths: { [string]: any } }
  local value = storage.read(files.CHOICES)
  local source: any = if type(value) == "table" then value else {}

  return {
    ways = if type(source.ways) == "table" then source.ways else {},
    paths = if type(source.paths) == "table" then source.paths else {},
  }
end

-- The scripts beside curl-impersonate say what it can look like. Those in the image have to be asked for.
local function targetsInImage(): { string }
  local tool = tools.find("curl-impersonate")

  if engine == nil or tool == nil or tool.image == nil then
    return {}
  end

  local command = plan.container(engine, tool.image, "ls", {})
  table.insert(command, "/usr/local/bin")
  local list: { string } = {}

  for name in string.gmatch(commands.run(command).stdout, "%S+") do
    table.insert(list, name)
  end

  return list
end

-- Fills in what the session says about tools.
function M.look(session: sessions.Session)
  local command = { "sh", "-c", LOOK, "sh", files.path(files.TOOLS) or "" }
  local list, targets = names(), {}
  local output = commands.run(table.move(list, 1, #list, #command + 1, command)).stdout
  found, flatpaks, engine = { commands = {}, images = {}, downloads = {} }, {}, nil

  for line in string.gmatch(output, "[^\n]+") do
    local kind, rest = string.match(line, "^(%l+) (.+)$")

    if kind and rest and READERS[kind] then
      READERS[kind](rest, targets)
    end
  end

  local chosen = choices()

  for _, tool in tools.ALL do
    local path = chosen.paths[tool.id]
    local before = session.tools[tool.id]
    local state = tools.state(tool, found, chosen.ways[tool.id], if type(path) == "string" then path else nil)
    state.version = if before and before.way == state.way then before.version else nil
    session.tools[tool.id] = state
  end

  if session.tools["curl-impersonate"].way == "container" then
    targets = targetsInImage()
  end

  session.targets = tools.targets(targets)
  session.engine = if engine then engine.name else nil
  session.browsers = browsersFound()
  session.isReady = true
end

-- The program and the folder it is in, for the way in use. Ends the work when there is none.
function M.runner(session: sessions.Session, id: string): plan.Runner
  local tool = tools.find(id) :: tools.Tool
  local state = session.tools[id]
  local way = if state then state.way else nil

  if way == "path" then
    return { path = state.path }
  elseif way == "system" then
    return { path = found.commands[tool.command] }
  elseif way == "download" then
    return { path = found.downloads[id] }
  elseif way == "container" then
    return { image = tool.image, engine = engine }
  end

  return commands.fail("missing", "", id) :: any
end

-- The start of the command of a browser: its program, or Flatpak with the folder it may see.
function M.browser(id: string, folder: string): { string }
  local browser = browsers.find(id)
  local path = if browser then commandOf(browser) else nil
  local flatpak = if browser then browser.flatpak else nil

  if path then
    return { path }
  elseif flatpak and flatpaks[flatpak] then
    return { "flatpak", "run", `--filesystem={folder}`, flatpak }
  end

  return commands.fail("browser", id) :: any
end

-- Asks each tool that is there for its version. Slow, so only for the page that shows it.
function M.versions(session: sessions.Session)
  for _, tool in tools.ALL do
    local state = session.tools[tool.id]

    if state.way == "container" and tool.image then
      state.version = string.match(tool.image, ":([^:]+)$")
    elseif state.way and state.version == nil and tool.id ~= "certutil" then
      local runner = M.runner(session, tool.id)
      local result = commands.run({ runner.path :: string, "--version" }, VERSION_MS)
      state.version = string.match(result.stdout, "%d+%.[%d%.]+")
    end
  end
end

local function releaseFile(tool: tools.Tool): tools.File
  local fixed = if tool.files then tool.files[machine.processor] else nil
  local release = tool.release

  if fixed then
    return fixed
  elseif release == nil then
    return commands.fail("download", machine.processor, tool.id) :: any
  end

  local response: HttpResponse = flow.await(function(onDone)
    if not noctalia.http({ url = string.format(GITHUB, release.repository) }, onDone) then
      onDone({ ok = false, status = 0, body = "" })
    end
  end)
  local file = if response.status == 200
    then tools.asset(tool, noctalia.json.decode(response.body), machine.processor)
    else nil

  if file == nil then
    commands.fail("download", `github.com: {response.status}`, tool.id)
  end

  return file :: tools.File
end

local function download(tool: tools.Tool, report: Report)
  local work: sessions.Work = { tool = tool.id, way = "download", step = "download", line = "", share = 0 }
  report(work)
  local file = releaseFile(tool)
  local path = files.path(`{files.TOOLS}/{tool.id}`)

  if path == nil then
    commands.fail("download", "", tool.id)
  end

  local command: { string } = { "sh", "-c", DOWNLOAD, "sh", path :: string, file.url, file.digest }
  table.move(tool.binaries, 1, #tool.binaries, #command + 1, command)

  local code, line = commands.follow(job, command, function(said)
    local step, size = string.match(said, "^step (%l+)$"), tonumber((string.match(said, "^size (%d+)$")))

    if step then
      work.step, work.share, work.line = step :: any, nil, ""
      report(work)
    elseif size and file.size > 0 then
      work.share = math.min(1, size / file.size)
      work.line = string.format("%d / %d MB", size // MEGABYTE, file.size // MEGABYTE)
      report(work)
    end
  end)

  if code == BAD_DIGEST then
    commands.fail("digest", file.url, tool.id)
  elseif code ~= 0 then
    commands.fail("download", line, tool.id)
  end
end

local function pull(tool: tools.Tool, report: Report)
  if engine == nil then
    commands.fail("engine", "", tool.id)
  end

  local name = (engine :: plan.Engine).name
  local work: sessions.Work = { tool = tool.id, way = "container", step = "download", line = "" }
  report(work)

  local code, line = commands.follow(job, { name, "pull", tool.image :: string }, function(said)
    work.line = string.sub(said, 1, KILOBYTE)
    report(work)
  end)

  if code ~= 0 then
    commands.fail("engine", line, tool.id)
  end
end

function M.get(id: string, way: string, report: Report)
  local tool = tools.find(id)

  if tool and way == "download" and tools.canDownload(tool) then
    download(tool, report)
    M.choose(id, way)
  elseif tool and way == "container" and tool.image then
    pull(tool, report)
    M.choose(id, way)
  end
end

function M.cancel()
  commands.cancel(job)
end

-- Only what this plugin brought: a download, or the image. A tool of the system stays.
function M.remove(id: string, way: string, report: Report)
  local tool = tools.find(id)
  local folder = files.path(files.TOOLS)

  if tool == nil or folder == nil then
    return
  end

  report({ tool = id, way = way :: any, step = "remove", line = "" })

  if way == "download" then
    commands.run({ "rm", "-r", "--", `{folder}/{tool.id}` })
  elseif way == "container" and engine and tool.image then
    local result = commands.run({ engine.name, "rmi", tool.image })

    if result.exitCode ~= 0 then
      commands.fail("engine", commands.lastLine(result.stderr), id)
    end
  end
end

function M.choose(id: string, way: string)
  local chosen = choices()
  chosen.ways[id] = way
  storage.write(files.CHOICES, chosen)
end

function M.point(id: string, path: string)
  local chosen = choices()
  chosen.paths[id] = if path == "" then nil else path
  chosen.ways[id] = if path == "" then nil else "path"
  storage.write(files.CHOICES, chosen)
end

return table.freeze(M)
