--!strict
-- What commands print can be megabytes of progress bars, and a callback has 25 ms, which a pattern uses up after some
-- ten thousand characters. So the shell reads it, and only the few lines that count come here.

local M = {}

-- As a terminal shows a line in the end: without colors, and after a return only what replaced it.
local CLEAN =
  [=[clean() { LC_ALL=C sed 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/[[:space:]]*$//; s/.*\r//; s/[[:cntrl:]]//g; /[^ ]/!d'; }
]=]

-- Every line that problem.luau, abroot.luau, flatpak.luau or container.luau can look for.
local MARKS =
  [[error|err[:(]|^e: |^w: |fail|could not|unable to|problem|>>> |no known |noctalia: |is an update|no update]]

-- "$@" is the command and $0 the path its files start with. The exit code appears whole or not at all, after `.end`,
-- which has the lines with a mark and the last ones.
M.JOB = CLEAN
  .. [[
echo $$ >"$0.pid"
"$@" >"$0.out" 2>&1
code=$?
{
  clean <"$0.out" | grep -aiE ']]
  .. MARKS
  .. [[' | tail -n 30
  tail -c 65536 "$0.out" | clean | tail -n 10
} | tail -c 16384 >"$0.end"
echo $code >"$0.tmp"
mv "$0.tmp" "$0.exit"
rm "$0.pid"]]

-- "$@" is a command that lists packages: each becomes its name and versions with tabs between.
M.CHECK = CLEAN
  .. [[
output=$("$@")
code=$?
printf '%s\n' "$output" | clean | awk -F "'" '
  NF == 5 && $3 == " -> " { count = split($1, words, " "); print words[count] "\t" $2 "\t" $4; next }
  { print }'
exit $code]]

-- The last lines of each file up to "--", with the last state of each bar, and then the last operation in the first of
-- the logs after it that has one. A file longer than what is read starts with a cut line. Each starts with \30 and its path, the log with "log".
M.READ = CLEAN
  .. [[
while [ "$1" != -- ]; do
  printf '\036%s\n' "$1"
  tail -c 65536 "$1" | { [ "$(wc -c <"$1")" -le 65536 ] || read -r cut; clean; } | tac | awk '
    /^[0-9a-f]+ \[/ || /^Syncing / { if (seen[$1]++) next }
    { print; if (++count == 80) exit }' | tac
  shift
done
shift
for log; do
  if grep -qF '[Stage ' "$log"; then
    printf '\036log\n'
    tac "$log" | clean | awk '++count <= 80 || /\[Stage / { print } /\[Stage 0\]/ { exit }' | tac
    break
  fi
done 2>/dev/null]]

function M.command(script: string, name: string, arguments: { string }): { string }
  return table.move(arguments, 1, #arguments, 5, { "sh", "-c", script, name })
end

-- What READ prints, by path.
function M.parts(output: string): { [string]: string? }
  local parts: { [string]: string? } = {}

  for _, part in string.split(output, "\30") do
    local last = string.find(part, "\n", 1, true)

    if last then
      parts[string.sub(part, 1, last - 1)] = string.sub(part, last + 1)
    end
  end

  return parts
end

return table.freeze(M)
