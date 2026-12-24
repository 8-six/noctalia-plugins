-- Minimal stand-in for the host globals, for tests and benchmarks outside Noctalia.
local function encode(v: any): string
  if type(v) == "string" then
    return '"' .. v:gsub('[\\"]', "\\%0"):gsub("\n", "\\n") .. '"'
  elseif type(v) ~= "table" then
    return if v == nil then "null" else tostring(v)
  end

  local parts = {}
  if #v > 0 or next(v) == nil then
    for i, item in ipairs(v) do
      parts[i] = encode(item)
    end

    return "[" .. table.concat(parts, ",") .. "]"
  end

  local names = {}
  for k in v do
    table.insert(names, tostring(k))
  end

  table.sort(names)
  for i, k in names do
    parts[i] = encode(k) .. ":" .. encode(v[k])
  end

  return "{" .. table.concat(parts, ",") .. "}"
end

local clock = 1_800_000_000_000
noctalia = {
  json = {
    encode = encode,
    decode = function()
      return nil, "stub"
    end,
  },
  nowMs = function()
    return clock
  end,
  log = print,
  tr = function(key: string)
    return key
  end,
  trp = function(key: string, count: number)
    return key .. ":" .. count
  end,
  formatTime = function(pattern: string, seconds: number?)
    return os.date("!" .. pattern, seconds)
  end,
  getColor = function()
    return nil
  end,
  isDarkMode = function()
    return true
  end,
  getSetting = function()
    return nil
  end,
}
ui = setmetatable({}, {
  __index = function(self, kind)
    local make = function(props, children)
      return { type = kind, props = props or {}, children = children or {} }
    end
    rawset(self, kind, make)
    return make
  end,
})
