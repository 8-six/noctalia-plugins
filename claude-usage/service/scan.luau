--!strict
-- Adds up the transcripts of one folder. They are too large for a callback (hundreds of megabytes is common), so grep
-- keeps the lines that count and awk adds them. Only numbers, names of models and folders of open sessions come out.

local flow = require("../shared/flow.luau")
local folders = require("../lib/folders.luau")
local usage = require("../lib/usage.luau")

export type Found = { usage: usage.Usage, person: string?, organization: string? }

local DAY, DAYS = 86400, 7
local LONGEST_MS = 60000
local STAMP = "!%Y-%m-%dT%H:%M:%S" -- as the transcripts have it, in UTC

-- $1 the folder, $2 the file with the login, $3 the first day in seconds, $4 and $5 the start of today and of that day.
-- An answer is written once per block, always with the same id, and a forked session repeats it: it counts once.
local SCRIPT = [==[
export LC_ALL=C
[ -r "$2" ] && tr -d '\n' <"$2" | grep -o '"oauthAccount": *{[^{}]*' | head -n 1 | sed 's/^/profile	/'
for file in "$1"/sessions/*.json; do
  [ -r "$file" ] || continue
  pid=$(sed -n 's/.*"pid": *\([0-9]*\).*/\1/p' "$file" | head -n 1)
  start=$(sed -n 's/.*"procStart": *"\([0-9]*\)".*/\1/p' "$file" | head -n 1)
  [ -n "$pid" ] && [ -r "/proc/$pid/stat" ] || continue
  rest=$(sed 's/.*) //' "/proc/$pid/stat")
  [ -z "$start" ] || [ "$(echo "$rest" | cut -d ' ' -f 20)" = "$start" ] || continue
  # The file has no end of line, and sed would not add one.
  echo "$(sed -n 's/.*"cwd": *"\([^"]*\)".*/session	\1/p' "$file" | head -n 1)"
done
find "$1/projects" -name '*.jsonl' -newermt "@$3" -print0 2>/dev/null |
  xargs -0 -r grep -hE '"type":"assistant"|"structuredPatch":\[' |
  awk -v today="$4" -v first="$5" '
function text(from, key,  at, rest) {
  at = index(from, "\"" key "\":\"")
  if (!at) return ""
  rest = substr(from, at + length(key) + 4, 200)
  return substr(rest, 1, index(rest, "\"") - 1)
}
function number(from, key,  at) {
  at = index(from, "\"" key "\":")
  return at ? substr(from, at + length(key) + 3, 20) + 0 : 0
}
function after(from, mark,  at) {
  while (at = index(from, mark)) from = substr(from, at + length(mark))
  return from
}
/"type":"assistant"/ && /"usage":\{/ {
  tail = after($0, "\"usage\":{")
  time = text(tail, "timestamp")
  head = substr($0, index($0, "\"message\":{"), 4000)
  if (time < first || !match(head, /"id":"[A-Za-z0-9_-]+"/)) next
  id = substr(head, RSTART, RLENGTH)
  long = number(tail, "ephemeral_1h_input_tokens")
  n[id, 1] = number(tail, "input_tokens")
  n[id, 2] = number(tail, "output_tokens")
  n[id, 3] = number(tail, "cache_read_input_tokens")
  n[id, 4] = number(tail, "cache_creation_input_tokens") - long
  n[id, 5] = long
  prompt = n[id, 1] + n[id, 3] + n[id, 4] + long
  kind[id] = (time >= today ? "today" : "before") "\t" text(head, "model") "\t" \
    (prompt > 100000 ? "long" : "short") "\t" (text(tail, "speed") == "fast" ? "fast" : "standard")
  if (time > last) last = time
  next
}
/"toolUseResult":\{/ {
  result = after($0, "\"toolUseResult\":{")
  time = text(after($0, "\"uuid\":"), "timestamp")
  if (time < first) next
  slot = time >= today ? "today" : "before"
  if (index(result, "\"type\":\"create\"") == 1) {
    added[slot] += gsub(/\\n/, "", result)
    next
  }
  result = substr(result, index(result, "\"structuredPatch\":["))
  added[slot] += gsub(/[\[,]"\+/, "", result)
  removed[slot] += gsub(/[\[,]"-/, "", result)
}
END {
  for (id in kind) {
    kinds[kind[id]] = 1
    for (i = 1; i <= 5; i++) sum[kind[id], i] += n[id, i]
  }
  for (one in kinds) {
    printf "use\t%s", one
    for (i = 1; i <= 5; i++) printf "\t%.0f", sum[one, i]
    print ""
  }
  printf "lines\ttoday\t%d\t%d\nlines\tbefore\t%d\t%d\n", added["today"], removed["today"], added["before"], removed["before"]
  print "last\t" last
}'
]==]

local M = {}

local function field(profile: string, name: string): string?
  local value = string.match(profile, `"{name}": *"([^"\\]+)"`)

  return if value and value ~= "" then value else nil
end

-- Waits. nil when the programs failed, so that the numbers from before stay.
function M.read(folder: folders.Folder): (Found?, string?)
  local now = noctalia.nowMs() // 1000
  local clock = os.date("*t", now)
  local today = now - clock.hour * 3600 - clock.min * 60 - clock.sec
  local first = today - (DAYS - 1) * DAY
  local login = if folder.isDefault then `{folder.path}.json` else `{folder.path}/.claude.json`
  local command = {
    "sh",
    "-c",
    SCRIPT,
    "sh",
    folder.path,
    login,
    string.format("%d", first),
    os.date(STAMP, today),
    os.date(STAMP, first),
  }

  local result: CommandResult = flow.await(function(onDone)
    if not noctalia.runAsync(command, onDone, LONGEST_MS) then
      onDone({ exitCode = 1, stdout = "", stderr = "sh did not start", timedOut = false })
    end
  end)

  if result.exitCode ~= 0 or result.timedOut then
    return nil, if result.timedOut then "it took too long" else result.stderr
  end

  local profile = string.match(result.stdout, "profile\t([^\n]*)") or ""

  return {
    usage = usage.read(result.stdout),
    person = field(profile, "displayName"),
    organization = field(profile, "organizationName"),
  },
    nil
end

return table.freeze(M)
