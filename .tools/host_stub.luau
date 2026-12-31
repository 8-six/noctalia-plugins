--!strict
-- Minimal stand-in for the host globals, so that tests run outside Noctalia. It only has what `lib/` and `ui/`
-- use when a test loads them.

local NOW_MS = 1_800_000_000_000

local function encode(value: any): string
  if type(value) == "string" then
    local escaped = string.gsub(string.gsub(value, '[\\"]', "\\%0"), "\n", "\\n")
    return `"{escaped}"`
  end

  if type(value) ~= "table" then
    return if value == nil then "null" else tostring(value)
  end

  local parts: { string } = {}

  if #value > 0 or next(value) == nil then
    for i, item in value do
      parts[i] = encode(item)
    end

    return `[{table.concat(parts, ",")}]`
  end

  local names: { string } = {}

  for name in value do
    table.insert(names, tostring(name))
  end

  table.sort(names)

  for i, name in names do
    parts[i] = `{encode(name)}:{encode(value[name])}`
  end

  return `\{{table.concat(parts, ",")}}`
end

noctalia = {
  json = {
    encode = encode,
    decode = function()
      return nil, "stub"
    end,
  },
  string = {
    trim = function(text: string)
      return string.match(text, "^%s*(.-)%s*$")
    end,
  },
  nowMs = function()
    return NOW_MS
  end,
  log = print,
  tr = function(key: string)
    return key
  end,
  trp = function(key: string, count: number)
    return `{key}:{count}`
  end,
  formatTime = function(pattern: string, seconds: number?)
    return os.date(`!{pattern}`, seconds)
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
    local function make(props, children)
      return { type = kind, props = props or {}, children = children or {} }
    end

    rawset(self, kind, make)

    return make
  end,
})
