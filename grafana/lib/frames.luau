--!strict
-- /api/ds/query answers (data frames) to plain series and tables, plus the math on them.

local turns = require("../shared/turns.luau")
local types = require("./types.luau")
local util = require("./util.luau")

export type Series = {
  name: string,
  refId: string,
  unit: string?,
  times: { number },
  values: { number? },
}

export type Table = {
  columns: { string },
  numeric: { boolean },
  isTime: { boolean },
  rows: { { string } },
  raw: { { any } }, -- raw[row][column] may be nil
  total: number?, -- of the rows, when the answer had more
}

-- Text for every cell is slow to make, and charts rarely need it: a table is built when asked for.
export type LazyTable = () -> Table

export type Parsed = { series: { Series }, tables: { LazyTable }, errors: { string }, notices: { string } }

type Summary = {
  count: number,
  sum: number,
  min: number,
  max: number,
  first: number,
  last: number,
  increase: number,
}

type Frame = { name: string?, refId: string, fields: { any }, columns: { any } }
type Point = { bucket: number, value: number, from: number, to: number } -- the times of its samples

local MAX_ROWS = 5000
local BREATHE_ROWS, BREATHE_VALUES = 64, 1024 -- between two looks at the clock
local STEP_SAMPLES = 1000
local DAY_MS = 86400000
local GAP_STEPS = 2.5 -- a hole wider than this many typical steps is a real gap
local GENERIC_NAMES: { [string]: boolean } = { Value = true, value = true, ["Value #A"] = true, [""] = true }

local M = {}

-- One label shows its value; several show key=value pairs.
local function labelText(labels: any): string?
  local names: { string } = {}

  for name in util.asTable(labels) do
    if name ~= "__name__" then
      table.insert(names, name)
    end
  end

  if #names == 0 then
    return util.asText(util.asTable(labels).__name__)
  end

  if #names == 1 then
    return util.asText(labels[names[1]])
  end

  table.sort(names)

  for i, name in names do
    names[i] = `{name}={labels[name]}`
  end

  return table.concat(names, ", ")
end

local function displayName(frameName: string?, field: any, numberFields: number): string
  local config = util.asTable(field.config)
  local configured = util.asText(config.displayName) or util.asText(config.displayNameFromDS)

  if configured then
    return configured
  end

  local name = util.asText(field.name) or ""
  local isGeneric = GENERIC_NAMES[name] == true
  local labels = labelText(field.labels)

  if labels then
    return if isGeneric or numberFields == 1 then labels else `{name} {labels}`
  end

  if isGeneric and frameName then
    return frameName
  end

  return if name ~= "" then name else frameName or "?"
end

local function toNumber(value: any): number?
  if type(value) == "number" then
    return if value == value then value else nil
  end

  if type(value) == "boolean" then
    return if value then 1 else 0
  end

  return if type(value) == "string" then tonumber(value) else nil
end

-- Nearly always numbers already: then the column stays as it came, without a copy.
local function numbers(column: { any }, count: number): { number? }
  for i = 1, count do
    local value = column[i]

    if value ~= nil and type(value) ~= "number" then
      column[i] = toNumber(value)
    end

    if i % BREATHE_VALUES == 0 then
      turns.breathe()
    end
  end

  return column
end

local function addSeries(out: Parsed, frame: Frame, timeColumn: number, numberColumns: { number })
  local times = util.asTable(frame.columns[timeColumn])

  for _, index in numberColumns do
    local field = frame.fields[index]
    table.insert(out.series, {
      name = displayName(frame.name, field, #numberColumns),
      refId = frame.refId,
      unit = util.asText(util.asTable(field.config).unit),
      times = times,
      values = numbers(util.asTable(frame.columns[index]), #times),
    })
  end
end

local function cellText(value: any, isTime: boolean): string
  if value == nil then
    return ""
  end

  if type(value) == "table" then
    return "{…}"
  end

  if type(value) ~= "number" then
    return tostring(value)
  end

  if isTime then
    return noctalia.formatTime(if value % DAY_MS == 0 then "%d/%m/%Y" else "%d/%m/%Y %H:%M", value // 1000)
  end

  return string.format(if util.isWhole(value) then "%d" else "%.4g", value)
end

local function buildTable(frame: Frame): Table
  local result: Table = { columns = {}, numeric = {}, isTime = {}, rows = {}, raw = {} }
  local count = 0

  for i, field in frame.fields do
    result.columns[i] = displayName(frame.name, field, 1)
    result.numeric[i] = field.type == "number"
    result.isTime[i] = field.type == "time"
    count = math.max(count, table.maxn(util.asTable(frame.columns[i])))
  end

  for r = 1, math.min(count, MAX_ROWS) do
    local row = table.create(#frame.fields) :: { string }
    local raw: { any } = {}

    for c = 1, #frame.fields do
      raw[c] = util.asTable(frame.columns[c])[r]
      row[c] = cellText(raw[c], result.isTime[c])
    end

    result.rows[r], result.raw[r] = row, raw

    if r % BREATHE_ROWS == 0 then
      turns.breathe()
    end
  end

  result.total = count

  return result
end

local function lazyTable(frame: Frame): LazyTable
  local built: Table? = nil

  return function()
    local result = built or buildTable(frame)
    built = result

    return result
  end
end

local function addNotices(out: Parsed, schema: any)
  for _, notice in util.asTable(util.asTable(schema.meta).notices) do
    local text = util.asText(util.asTable(notice).text)

    if text and notice.severity ~= "info" then
      table.insert(out.notices, text)
    end
  end
end

local function readFrame(out: Parsed, refId: string, raw: any)
  local schema = util.asTable(util.asTable(raw).schema)
  local fields = util.asTable(schema.fields)

  if #fields == 0 then
    return
  end

  addNotices(out, schema)
  local timeColumn: number? = nil
  local numberColumns: { number } = {}

  for i, field in fields do
    if field.type == "time" then
      timeColumn = timeColumn or i
    elseif field.type == "number" then
      table.insert(numberColumns, i)
    end
  end

  local columns = util.asTable(util.asTable(raw.data).values)
  local frame: Frame = { name = util.asText(schema.name), refId = refId, fields = fields, columns = columns }

  if timeColumn and #numberColumns > 0 then
    addSeries(out, frame, timeColumn, numberColumns)
  end

  table.insert(out.tables, lazyTable(frame))
end

function M.parse(response: any): Parsed
  local out: Parsed = { series = {}, tables = {}, errors = {}, notices = {} }
  local results = util.asTable(response).results

  if type(results) ~= "table" then
    table.insert(out.errors, "invalid_response")
    return out
  end

  local refIds: { string } = {}

  for refId in results do
    table.insert(refIds, refId)
  end

  table.sort(refIds)

  for _, refId in refIds do
    local result = util.asTable(results[refId])
    local message = util.asText(result.error)

    if message then
      table.insert(out.errors, `{refId}: {message}`)
    end

    for _, frame in util.asTable(result.frames) do
      readFrame(out, refId, frame)
      turns.breathe()
    end
  end

  return out
end

-- The number columns of a table as series, when it has a time column.
function M.seriesFromTable(source: Table): { Series }
  local timeColumn = table.find(source.isTime, true)
  local list: { Series } = {}

  if timeColumn == nil then
    return list
  end

  local times = table.create(#source.raw) :: { number }

  for r, row in source.raw do
    times[r] = toNumber(row[timeColumn]) or 0
  end

  for c, name in source.columns do
    if not source.numeric[c] then
      continue
    end

    local values = table.create(#source.raw) :: { number? }

    for r, row in source.raw do
      values[r] = toNumber(row[c])
    end

    table.insert(list, { name = name, refId = "A", times = times, values = values })
    turns.breathe()
  end

  return list
end

-- One pass over the samples that exist; nil when there are none. `count` tells how many places `values` has: with holes,
-- its own length can stop at any of them.
function M.summarize(values: { number? }, count: number): Summary?
  local summary: Summary? = nil

  for i = 1, count do
    local value = values[i]

    if i % BREATHE_VALUES == 0 then
      turns.breathe()
    end

    if value == nil then
      continue
    end

    if summary == nil then
      summary = { count = 1, sum = value, min = value, max = value, first = value, last = value, increase = 0 }
      continue
    end

    summary.count += 1
    summary.sum += value
    summary.min = math.min(summary.min, value)
    summary.max = math.max(summary.max, value)
    summary.increase += math.max(0, value - summary.last)
    summary.last = value
  end

  return summary
end

-- The value that sorting would leave at `place`. It moves the others around, and is made in turns, which `table.sort`
-- cannot be.
function M.nth(values: { number }, place: number): number
  local low, high = 1, #values

  while low < high do
    local pivot = values[(low + high) // 2]
    local left, right = low, high

    while left <= right do
      while values[left] < pivot do
        left += 1
      end

      while values[right] > pivot do
        right -= 1
      end

      if left <= right then
        values[left], values[right] = values[right], values[left]
        left, right = left + 1, right - 1
      end

      if left % BREATHE_VALUES == 0 then
        turns.breathe()
      end
    end

    if place <= right then
      high = right
    elseif place >= left then
      low = left
    else
      break
    end
  end

  return values[place]
end

local function median(values: { number? }): number
  local present: { number } = {}

  for _, value in values :: { number } do
    table.insert(present, value)
  end

  local middle = (#present + 1) / 2

  return (M.nth(present, math.floor(middle)) + M.nth(present, math.ceil(middle))) / 2
end

local REDUCERS: { [string]: ((Summary) -> number)? } = {
  firstNotNull = function(s)
    return s.first
  end,
  count = function(s)
    return s.count
  end,
  sum = function(s)
    return s.sum
  end,
  mean = function(s)
    return s.sum / s.count
  end,
  min = function(s)
    return s.min
  end,
  max = function(s)
    return s.max
  end,
  range = function(s)
    return s.max - s.min
  end,
  diff = function(s)
    return s.last - s.first
  end,
  delta = function(s)
    return s.increase
  end,
}

-- A Grafana calculation over the samples; unknown names fall back to the last value.
function M.reduce(values: { number? }, count: number, calculation: string?): number?
  if calculation == "last" then
    return values[count]
  end

  if calculation == "first" then
    return values[1]
  end

  local summary = M.summarize(values, count)

  if summary == nil then
    return if calculation == "count" then 0 else nil
  end

  if calculation == "median" then
    return median(values)
  end

  local reducer = REDUCERS[calculation or ""]

  return if reducer then reducer(summary) else summary.last
end

-- The usual distance between samples; a median resists holes, and a part of a long list tells it as well.
local function typicalStep(times: { number }): number
  if #times < 2 then
    return 0
  end

  local steps: { number } = {}

  for i = 2, #times, math.max(1, #times // STEP_SAMPLES) do
    table.insert(steps, times[i] - times[i - 1])
  end

  table.sort(steps)

  return steps[(#steps + 1) // 2]
end

-- Average per bucket, only for buckets that have samples.
local function average(series: Series, fromMs: number, toMs: number, buckets: number): { Point }
  local points: { Point } = {}
  local size = (toMs - fromMs) / buckets
  local count = 0

  for i, time in series.times do
    local value = series.values[i]

    if i % BREATHE_VALUES == 0 then
      turns.breathe()
    end

    if value == nil or time < fromMs or time > toMs then
      continue
    end

    local bucket = math.min((time - fromMs) // size, buckets - 1)
    local point = points[#points]

    if point and point.bucket == bucket then
      count += 1
      point.value += (value - point.value) / count
      point.to = time
    else
      count = 1
      table.insert(points, { bucket = bucket, value = value, from = time, to = time })
    end
  end

  return points
end

-- Lines through the points, apart where more than `maxHole` has no sample. Columns side by side are always together.
local function join(points: { Point }, maxHole: number): { types.Segment }
  local segments: { types.Segment } = {}
  local previous: Point? = nil

  for _, point in points do
    local segment = segments[#segments]

    if previous and segment and (point.bucket - previous.bucket == 1 or point.from - previous.to <= maxHole) then
      local distance = point.bucket - previous.bucket

      for step = 1, distance do
        table.insert(segment.values, previous.value + (point.value - previous.value) * step / distance)
      end
    else
      table.insert(segments, { at = point.bucket, values = { point.value } })
    end

    previous = point
  end

  return segments
end

-- Fits the series into `buckets` equal columns: averages dense data, draws a line between sparse
-- samples and leaves a hole where data is really missing. Samples without a rhythm would be all holes: with more than
-- `most` lines, only the wider ones stay.
function M.resample(series: Series, fromMs: number, toMs: number, buckets: number, most: number?): { types.Segment }
  if toMs <= fromMs then
    return {}
  end

  local points = average(series, fromMs, toMs, buckets)
  local maxHole = math.max(1, typicalStep(series.times) * GAP_STEPS)
  local segments = join(points, maxHole)

  while #segments > (most or math.huge) do
    maxHole *= 2
    segments = join(points, maxHole)
  end

  return segments
end

-- The value drawn in a column, or nil inside a hole.
function M.valueAt(segments: { types.Segment }, column: number): number?
  for _, segment in segments do
    if column >= segment.at then
      local value = segment.values[column - segment.at + 1]

      if value then
        return value
      end
    end
  end

  return nil
end

return table.freeze(M)
