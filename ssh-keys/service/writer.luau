--!strict
-- Writes the files for git and ssh in the folder of the plugin, and one line in each file of the user that includes
-- them. Nothing else of the user is written.

local client = require("../lib/client.luau")
local log = require("../lib/log.luau")
local session = require("./session.luau")
local written = require("../lib/written.luau")

local SSH_FOLDER, SSH_CONFIG = "~/.ssh", "~/.ssh/config"
local GIT_CONFIG = "~/.gitconfig"
local FOLDERS = { "git", "ssh", "keys", "bin", "backup" }
local OWN = { "git", "keys" } -- where a file goes away with its account

local LEAST_GIT = 2036 -- 2.36: the first with `hasconfig:remote.*.url`

local isWriting, isAgain = false, false

local M = {}

local function fail(file: string, err: string?)
  log.error(`{file} could not be changed: {err}`)
  session.state.problem = { file = file, line = err or "" }
end

-- git reads both, and the one in the home last.
local function gitConfig(): string
  local base = noctalia.getenv("XDG_CONFIG_HOME")
  local other = `{if base and base ~= "" then base else "~/.config"}/git/config`

  return if not noctalia.fileExists(GIT_CONFIG) and noctalia.fileExists(other) then other else GIT_CONFIG
end

local function write(path: string, content: string, isProgram: boolean): string?
  if noctalia.fileExists(path) and noctalia.readFile(path) == content then
    return nil
  end

  local temporary = `{path}.tmp`
  local isWritten, err = noctalia.writeFile(temporary, content)

  if not isWritten then
    return err or "?"
  end

  if isProgram then
    local result = session.run({ "chmod", "700", noctalia.expandPath(temporary) })

    if result.exitCode ~= 0 then
      return result.stderr
    end
  end

  local isRenamed, renameErr = noctalia.renameFile(temporary, path)

  return if isRenamed then nil else renameErr or "?"
end

local function sweep(folder: string, files: written.Files)
  for _, part in OWN do
    for _, name in noctalia.listDir(`{folder}/{part}`) or {} do
      if files[`{part}/{name}`] == nil then
        noctalia.removeFile(`{folder}/{part}/{name}`)
      end
    end
  end
end

-- The file stays where it is, with its mode, and a link to it stays a link. The first time a copy is kept.
local function link(target: written.Target, path: string, folder: string, isWanted: boolean): string?
  local content = ""

  if noctalia.fileExists(path) then
    local found, err = noctalia.readFile(path)

    if found == nil then
      return err or "?"
    end

    content = found
  end

  local changed = written.unlinked(target, content, folder)

  if isWanted then
    changed = if written.isLinked(target, content, folder) then content else written.linked(target, content, folder)
  end

  if changed == content then
    return nil
  end

  local backup = `{folder}/backup/{target}`

  if content ~= "" and not noctalia.fileExists(backup) then
    local isKept, err = noctalia.writeFile(backup, content)

    if not isKept then
      return err or "?"
    end
  end

  local isWritten, err = noctalia.writeFile(path, changed)

  return if isWritten then nil else err or "?"
end

local function linkBoth(folder: string, isWanted: boolean)
  if isWanted and not noctalia.fileExists(SSH_FOLDER) then
    session.run({ "mkdir", "-m", "700", "-p", noctalia.expandPath(SSH_FOLDER) })
  end

  session.state.links = {}

  for _, one in { { target = "ssh", path = SSH_CONFIG }, { target = "git", path = gitConfig() } } do
    local err = link(one.target :: written.Target, one.path, folder, isWanted)

    if err then
      fail(one.path, err)
    end

    table.insert(session.state.links, { path = one.path, isLinked = isWanted and err == nil })
  end

  table.sort(session.state.links, function(a: client.Link, b: client.Link): boolean
    return a.path < b.path
  end)
end

local function apply()
  local paths, book = session.paths(), session.state.book

  if paths == nil then
    return
  elseif not written.isUsable(paths) then
    fail(paths.folder, "quotes, % and \\ cannot be in this path")
    return
  end

  session.state.problem = nil

  for _, name in FOLDERS do
    noctalia.mkdirAll(`{paths.folder}/{name}`)
  end

  local files = written.files(book, paths)

  for name, content in files do
    local err = write(`{paths.folder}/{name}`, content, string.sub(name, 1, 4) == "bin/")

    if err then
      fail(name, err)
      return
    end
  end

  linkBoth(paths.folder, book.choices.isOn and #book.accounts > 0)
  sweep(paths.folder, files)
end

-- From work that waits. A change that comes meanwhile is written after it.
function M.apply()
  if isWriting then
    isAgain = true
    return
  end

  isWriting = true

  repeat
    isAgain = false
    apply()
  until not isAgain

  isWriting = false
  session.publish()
end

-- When the plugin is removed. Nothing can wait then.
function M.leave()
  local paths = session.paths()

  if paths then
    link("ssh", SSH_CONFIG, paths.folder, false)
    link("git", gitConfig(), paths.folder, false)
  end
end

-- Whether git has what the rules need, and what a new account starts with. The line of ours is the last one, so what it adds is not asked for.
function M.askGit()
  local version = session.run({ "git", "--version" })
  local major, minor = string.match(version.stdout, "(%d+)%.(%d+)")
  local number = (tonumber(major) or 0) * 1000 + (tonumber(minor) or 0)
  session.state.git = if major == nil then "missing" elseif number < LEAST_GIT then "old" else "ok"

  local function ask(name: string): string
    local result = session.run({ "git", "config", "--global", "--no-includes", "--get", name })

    return if result.exitCode == 0 then string.match(result.stdout, "^([^\n]*)") or "" else ""
  end

  session.state.author, session.state.mail = ask("user.name"), ask("user.email")
  session.publish()
end

return table.freeze(M)
