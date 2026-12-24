--!strict
-- The smallest useful test helper. Run a test file with `just test`.

local failures, passed = 0, 0

local M = {}

local function same(a: any, b: any): boolean
  if type(a) ~= "table" or type(b) ~= "table" then
    return a == b
  end

  for k, v in a do
    if not same(v, b[k]) then
      return false
    end
  end

  for k in b do
    if a[k] == nil then
      return false
    end
  end

  return true
end

local function show(value: any): string
  return noctalia.json.encode(value) or tostring(value)
end

-- Compares by structure.
function M.check(name: string, got: any, want: any)
  if same(got, want) then
    passed += 1
    return
  end

  failures += 1
  print(`FAIL {name}\n  got  {show(got)}\n  want {show(want)}`)
end

-- Last line of every test file: prints the totals and fails the run when a check failed.
function M.finish()
  print(`{passed} passed, {failures} failed`)

  if failures > 0 then
    error("tests failed", 0)
  end
end

return table.freeze(M)
