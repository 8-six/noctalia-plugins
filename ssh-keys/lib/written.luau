--!strict
-- The files for git and ssh, made from the accounts and the servers. The user's own files only get a line that
-- includes them.

local address = require("./address.luau")
local book = require("./book.luau")

export type Paths = { folder: string, socket: string }
export type Target = "git" | "ssh"
export type Files = { [string]: string } -- by their name in the folder
type Rule = { account: book.Account, place: address.Address, order: number }

local GIT, SSH, USES, RECORD, SIGN = "git/config", "ssh/config", "uses.log", "bin/record", "bin/sign"
local HEAD = "# Written by the SSH keys plugin of Noctalia, which replaces this file."
local KNOWN = { "github.com", "gitlab.com", "bitbucket.org", "codeberg.org" }
local NOBODY = "," -- a name that git refuses, also when the user has one of their own

-- ssh runs it while it reads its configuration, and it always fails, so that nothing of the configuration hangs on it. It
-- finds the repository in the arguments of ssh. What else runs on a server may have a password in it, so it is left out.
local RECORD_SCRIPT = [==[#!/bin/sh
[ -z "$NOCTALIA_SSH_TEST" ] || exit 1
umask 077
words=$(tr '\n\0' ' \n' <"/proc/$PPID/cmdline" 2>/dev/null) || exit 1
first=1 skip= to= what= path=
while IFS= read -r word; do
  if [ -n "$first" ]; then first=
  elif [ -n "$skip" ]; then skip=
  elif [ -z "$to" ]; then
    case $word in
      -G) exit 1 ;;
      -*[BbcDEeFIiJLlmOoPpQRSWw]) skip=1 ;;
      -*) ;;
      *) to=$word ;;
    esac
  else
    case $word in
      "git-upload-pack "* | "git upload-pack "*) what=fetch path=${word#*pack } ;;
      "git-receive-pack "* | "git receive-pack "*) what=push path=${word#*pack } ;;
    esac
    break
  fi
done <<END
$words
END
[ "$1" != none ] || [ -n "$what" ] || exit 1
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$1" "$2" "${what:-connect}" "$to" "$path" >>"${0%/*}/../uses.log"
exit 1
]==]

-- git runs it in place of ssh-keygen. 1Password has a program of its own for this, which containers do not see.
local SIGN_SCRIPT = [==[#!/bin/sh
if [ "$2" = sign ] && [ "$(git config --get noctalia.records)" = true ]; then
  for file; do :; done
  case $(head -c 5 "$file" 2>/dev/null) in
    "tree ") what=commit ;;
    *) what=tag ;;
  esac
  remote=$(git config --get remote.origin.url | sed 's#//[^/@]*@#//#')
  (
    umask 077
    printf '%%s\t%%s\t%%s\t%%s\t%%s\t%%s\n' "$(date +%%s)" account "$(git config --get noctalia.account)" \
      "$what" "$remote" "${PWD##*/}" >>"${0%%/*}/../uses.log"
  )
fi
SSH_AUTH_SOCK=%s exec ssh-keygen "$@"
]==]

local M = { GIT = GIT, SSH = SSH, USES = USES, RECORD = RECORD, SIGN = SIGN }

-- A value of git's configuration.
local function quoted(value: string): string
  return `"{string.gsub(value, '[\\"]', "\\%0")}"`
end

-- What ssh connects to instead of the host. The ending is of no real name, so without our configuration it goes nowhere.
function M.alias(one: book.Account, place: address.Address): string
  local port = if place.port then `-{place.port}` else ""

  return `{one.id}.{place.host}{port}.noctalia`
end

local function accountFile(one: book.Account): string
  return `git/{one.id}`
end

local function keyFile(id: string): string
  return `keys/{id}.pub`
end

local function spellings(path: string): { string }
  local small = string.lower(path)

  return if small == path then { path } else { path, small }
end

-- The ways to write where a remote begins: with `:` or `/` before the path.
local function starts(place: address.Address, hasHttps: boolean): { string }
  local user, host = place.user, place.host

  if place.port then
    return { `ssh://{user}@{host}:{place.port}/` }
  end

  local found = { `{user}@{host}:`, `ssh://{user}@{host}/` }

  if hasHttps then
    table.insert(found, `https://{host}/`)
  end

  return found
end

local function rewrite(rule: Rule, endings: { string }, hasHttps: boolean): { string }
  local place = rule.place
  local target = `{place.user}@{M.alias(rule.account, place)}:`
  local lines: { string } = {}

  for _, path in if place.path == "" then { "" } else spellings(place.path) do
    for _, ending in endings do
      table.insert(lines, `[url "{target}{path}{ending}"]`)

      for _, start in starts(place, hasHttps) do
        table.insert(lines, `  insteadOf = {quoted(`{start}{path}{ending}`)}`)
      end
    end
  end

  return lines
end

-- A path with two names may be a repository, or a group with others in it. `acme/app` also begins `acme/app2`, so the
-- bare name only counts inside a repository that has the rule.
local function endingsOf(place: address.Address): { string }
  local depth = address.depth(place)

  return if depth == 0 then { "" } elseif depth == 1 then { "/" } else { ".git", "/" }
end

local function conditions(place: address.Address): { string }
  local found: { string } = {}
  local hasHost = { `*://{place.host}/`, `*://*@{place.host}/`, `*@{place.host}:` }

  if place.port then
    hasHost = { `ssh://*@{place.host}:{place.port}/` }
  end

  for _, start in hasHost do
    for _, path in if place.path == "" then { "" } else spellings(place.path) do
      if address.depth(place) > 1 then
        table.insert(found, `{start}{path}`)
        table.insert(found, `{start}{path}.git`)
      end

      table.insert(found, if path == "" then `{start}**` else `{start}{path}/**`)
    end
  end

  return found
end

-- From the shortest to the longest, since the last one that fits counts. Of two alike, the first account counts.
local function rulesOf(shown: book.Book): { Rule }
  local rules: { Rule } = {}

  for i, one in shown.accounts do
    for _, place in one.places do
      table.insert(rules, { account = one, place = place, order = i })
    end
  end

  table.sort(rules, function(a: Rule, b: Rule): boolean
    if #a.place.path ~= #b.place.path then
      return #a.place.path < #b.place.path
    end

    return if a.order == b.order then a.place.path < b.place.path else a.order > b.order
  end)

  return rules
end

-- A whole host for the account that takes what has no rule, unless another one has that host.
local function fallbackRules(shown: book.Book, one: book.Account): { Rule }
  local rules: { Rule } = {}
  local isTaken: { [string]: boolean? } = {}

  for _, rule in rulesOf(shown) do
    if rule.place.path == "" then
      isTaken[address.text(rule.place)] = true
    end
  end

  for _, place in one.places do
    local whole: address.Address = { host = place.host, path = "", user = place.user, port = place.port }
    local key = address.text(whole)

    if not isTaken[key] then
      isTaken[key] = true
      table.insert(rules, { account = one, place = whole, order = 0 })
    end
  end

  return rules
end

local function joined(lines: { string }): string
  return `{table.concat(lines, "\n")}\n`
end

local function append(lines: { string }, more: { string })
  table.move(more, 1, #more, #lines + 1, lines)
end

local function gitFile(shown: book.Book, folder: string): string
  local lines, choices = { HEAD }, shown.choices
  local rules = rulesOf(shown)
  local fallback: book.Account? = if choices.policy == "account"
    then book.find(shown.accounts, choices.fallback)
    else nil

  if choices.policy == "block" then
    append(lines, { "[user]", `  name = {quoted(NOBODY)}`, "  useConfigOnly = true" })
  elseif fallback then
    append(lines, { "[include]", `  path = {quoted(`{folder}/{accountFile(fallback)}`)}` })

    for _, rule in fallbackRules(shown, fallback) do
      append(lines, rewrite(rule, { "" }, choices.rewritesHttps))
    end
  end

  for _, rule in rules do
    append(lines, rewrite(rule, endingsOf(rule.place), choices.rewritesHttps))
  end

  for _, rule in rules do
    for _, condition in conditions(rule.place) do
      table.insert(lines, `[includeIf "hasconfig:remote.*.url:{condition}"]`)
      table.insert(lines, `  path = {quoted(`{folder}/{accountFile(rule.account)}`)}`)
    end
  end

  return joined(lines)
end

local function identity(shown: book.Book, one: book.Account, folder: string): string
  local choices = shown.choices
  local signer = book.signer(one)
  local key = if signer then book.keyOf(shown, signer) else nil
  local lines = { HEAD, "[user]", `  name = {quoted(one.author)}`, `  email = {quoted(one.mail)}` }

  if key then
    append(lines, {
      `  signingKey = {quoted(`key::{key.kind} {key.blob}`)}`,
      "[gpg]",
      "  format = ssh",
      '[gpg "ssh"]',
      `  program = {quoted(`{folder}/{SIGN}`)}`,
    })
  end

  append(lines, {
    "[commit]",
    `  gpgSign = {key ~= nil and choices.signsCommits}`,
    "[tag]",
    `  gpgSign = {key ~= nil and choices.signsTags}`,
    "[noctalia]",
    `  account = {one.id}`,
    `  records = {choices.recordsUses}`,
  })

  for _, place in one.places do
    if address.depth(place) > 1 then
      append(lines, rewrite({ account = one, place = place, order = 0 }, { "" }, choices.rewritesHttps))
    end
  end

  return joined(lines)
end

local function login(paths: Paths, id: string): { string }
  return {
    `  IdentityAgent "{paths.socket}"`,
    `  IdentityFile "{paths.folder}/{keyFile(id)}"`,
    "  IdentitiesOnly yes",
  }
end

-- Its own block, because its condition never holds.
local function record(paths: Paths, hosts: { string }, kind: string, id: string): string
  return `Match originalhost {table.concat(hosts, ",")} exec "'{paths.folder}/{RECORD}' {kind} {id}"`
end

local function accountHosts(shown: book.Book, paths: Paths): { string }
  local lines: { string } = {}

  for _, one in shown.accounts do
    local isWritten: { [string]: boolean? } = {}

    for _, place in one.places do
      local alias = M.alias(one, place)

      if not isWritten[alias] then
        isWritten[alias] = true

        if shown.choices.recordsUses then
          table.insert(lines, record(paths, { alias }, "account", one.id))
        end

        append(lines, {
          `Host {alias}`,
          `  HostName {place.host}`,
          `  HostKeyAlias {if place.port then `[{place.host}]:{place.port}` else place.host}`,
          `  Port {place.port or 22}`,
        })
        append(lines, login(paths, one.id))
      end
    end
  end

  return lines
end

local function serverHosts(shown: book.Book, paths: Paths): { string }
  local lines: { string } = {}

  for _, one in book.sortedServers(shown) do
    if shown.choices.recordsUses then
      table.insert(lines, record(paths, one.hosts, "server", one.id))
    end

    table.insert(lines, `Host {table.concat(one.hosts, " ")}`)

    if one.user ~= "" then
      table.insert(lines, `  User {one.user}`)
    end

    if one.port then
      table.insert(lines, `  Port {one.port}`)
    end

    if one.jump ~= "" then
      table.insert(lines, `  ProxyJump {one.jump}`)
    end

    if one.forwards then
      table.insert(lines, `  ForwardAgent "{paths.socket}"`)
    end

    append(lines, login(paths, `server-{one.id}`))
  end

  return lines
end

-- Where a remote goes that no rule changed.
local function plainHosts(shown: book.Book): { string }
  local hosts = table.clone(KNOWN)

  for _, one in shown.accounts do
    for _, place in one.places do
      if not table.find(hosts, place.host) then
        table.insert(hosts, place.host)
      end
    end
  end

  return hosts
end

local function sshFile(shown: book.Book, paths: Paths): string
  local lines = { HEAD }
  append(lines, accountHosts(shown, paths))
  append(lines, serverHosts(shown, paths))

  if shown.choices.recordsUses then
    table.insert(lines, record(paths, plainHosts(shown), "none", "-"))
  end

  return joined(lines)
end

local function word(text: string): string
  return `'{string.gsub(text, "'", [['\'']])}'`
end

-- False for a folder that the files cannot name.
function M.isUsable(paths: Paths): boolean
  return not string.find(paths.folder .. paths.socket, "[%c'\"\\%%]")
end

function M.files(shown: book.Book, paths: Paths): Files
  local files: Files = {
    [GIT] = gitFile(shown, paths.folder),
    [SSH] = sshFile(shown, paths),
    [RECORD] = RECORD_SCRIPT,
    [SIGN] = string.format(SIGN_SCRIPT, word(paths.socket)),
  }

  local function addKey(id: string, blob: string)
    local key = book.keyOf(shown, blob)

    if key then
      files[keyFile(id)] = `{key.kind} {key.blob} {key.name}\n`
    end
  end

  for _, one in shown.accounts do
    files[accountFile(one)] = identity(shown, one, paths.folder)
    addKey(one.id, one.key)
  end

  for _, one in shown.servers do
    addKey(`server-{one.id}`, one.key)
  end

  return files
end

-- The lines for the user's own files. The one of ssh has to be above every `Host`, and the one of git below everything:
-- ssh takes the first value that it finds, and git the last.
function M.line(target: Target, folder: string): string
  return if target == "ssh" then `Include "{folder}/{SSH}"` else `[include] path = {quoted(`{folder}/{GIT}`)}`
end

local function trimmed(line: string): string
  return string.match(line, "^%s*(.-)%s*$") or ""
end

-- Whether the line is where it counts.
function M.isLinked(target: Target, content: string, folder: string): boolean
  local wanted, lines = M.line(target, folder), string.split(content, "\n")
  local first, last, step = 1, #lines, 1

  if target == "git" then
    first, last, step = #lines, 1, -1
  end

  for i = first, last, step do
    local line = trimmed(lines[i])

    if line ~= "" and string.sub(line, 1, 1) ~= "#" then
      return line == wanted
    end
  end

  return false
end

function M.unlinked(target: Target, content: string, folder: string): string
  local kept: { string } = {}

  for _, line in string.split(content, "\n") do
    if trimmed(line) ~= M.line(target, folder) then
      table.insert(kept, line)
    end
  end

  return table.concat(kept, "\n")
end

function M.linked(target: Target, content: string, folder: string): string
  local line, rest = M.line(target, folder), M.unlinked(target, content, folder)

  if target == "ssh" then
    return `{line}\n{rest}`
  end

  return if rest == "" or string.sub(rest, -1) == "\n" then `{rest}{line}\n` else `{rest}\n{line}\n`
end

return table.freeze(M)
