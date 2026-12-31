--!strict
-- Draws a QR code: bytes, with the lowest correction, in the smallest of the first 20 sizes that has room.

-- By size: the correction of a block, and how many blocks there are.
local CORRECTION = { 7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28 }
local BLOCKS = { 1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8 }
local BYTES = 4 -- the mark of the mode
local PADDING = { 0xec, 0x11 }
-- Level L with the mask that turns every second module. Readers know all eight; this one needs no comparing.
local FORMAT = 0x77c4
local QUIET = 4 -- modules around it, or readers do not find it

type Grid = { size: number, isDark: { boolean }, isFixed: { boolean } }

local M = { MOST = 858 } -- letters

-- Multiplies as the correction does, in the field of 256.
local function times(one: number, other: number): number
  local product = 0

  for bit = 7, 0, -1 do
    product = bit32.bxor(product * 2, bit32.rshift(product, 7) * 0x11d)
    product = bit32.bxor(product, bit32.extract(other, bit) * one)
  end

  return product
end

local function divisorOf(degree: number): { number }
  local divisor: { number } = table.create(degree, 0)
  local root = 1
  divisor[degree] = 1

  for _ = 1, degree do
    for i = 1, degree do
      divisor[i] = bit32.bxor(times(divisor[i], root), divisor[i + 1] or 0)
    end

    root = times(root, 2)
  end

  return divisor
end

local function correctionOf(data: { number }, divisor: { number }): { number }
  local rest: { number } = table.create(#divisor, 0)

  for _, value in data do
    local factor = bit32.bxor(value, table.remove(rest, 1) :: number)
    table.insert(rest, 0)

    for i, coefficient in divisor do
      rest[i] = bit32.bxor(rest[i], times(coefficient, factor))
    end
  end

  return rest
end

-- How many bytes a size has in all, without what readers find it by.
local function capacity(version: number): number
  local modules = (16 * version + 128) * version + 64

  if version >= 2 then
    local marks = version // 7 + 2
    modules -= (25 * marks - 10) * marks - 55

    if version >= 7 then
      modules -= 36
    end
  end

  return modules // 8
end

local function versionFor(length: number): number?
  for version, correction in CORRECTION do
    local header = if version < 10 then 2 else 3

    if length + header <= capacity(version) - correction * BLOCKS[version] then
      return version
    end
  end

  return nil
end

-- The mode, the length and the text, filled up to `room` bytes.
local function dataOf(text: string, version: number, room: number): { number }
  local data: { number } = {}
  local bits, count = 0, 0

  local function add(value: number, size: number)
    bits, count = bits * 2 ^ size + value, count + size

    while count >= 8 do
      count -= 8
      table.insert(data, bits // 2 ^ count)
      bits %= 2 ^ count
    end
  end

  add(BYTES, 4)
  add(#text, if version < 10 then 8 else 16)

  for i = 1, #text do
    add(string.byte(text, i), 8)
  end

  add(0, 4)

  for i = 1, room - #data do
    table.insert(data, PADDING[(i - 1) % 2 + 1])
  end

  return data
end

-- The blocks with their correction, one byte of each in turn. The first ones are a byte shorter.
local function woven(data: { number }, version: number): { number }
  local count, correction, total = BLOCKS[version], CORRECTION[version], capacity(version)
  local shortBlocks, size = count - total % count, total // count - correction
  local divisor = divisorOf(correction)
  local blocks: { { number } }, corrections: { { number } } = {}, {}
  local position = 1

  for i = 1, count do
    local length = if i <= shortBlocks then size else size + 1
    blocks[i] = table.move(data, position, position + length - 1, 1, {})
    corrections[i] = correctionOf(blocks[i], divisor)
    position += length
  end

  local list: { number } = {}

  for i = 1, size + 1 do
    for _, block in blocks do
      table.insert(list, block[i])
    end
  end

  for i = 1, correction do
    for _, block in corrections do
      table.insert(list, block[i])
    end
  end

  return list
end

local function fix(grid: Grid, x: number, y: number, isDark: boolean)
  if x >= 0 and y >= 0 and x < grid.size and y < grid.size then
    grid.isDark[y * grid.size + x], grid.isFixed[y * grid.size + x] = isDark, true
  end
end

-- Squares inside of each other, around a middle.
local function mark(grid: Grid, middleX: number, middleY: number, reach: number)
  for y = -reach, reach do
    for x = -reach, reach do
      local distance = math.max(math.abs(x), math.abs(y))
      fix(grid, middleX + x, middleY + y, if reach == 2 then distance ~= 1 else distance % 2 == 1 or distance == 0)
    end
  end
end

local function alignments(version: number, size: number): { number }
  local list: { number } = {}

  if version > 1 then
    local count = version // 7 + 2
    local step = (version * 8 + count * 3 + 5) // (count * 4 - 4) * 2
    list[1] = 6

    for i = 1, count - 1 do
      list[count - i + 1] = size - 7 - (i - 1) * step
    end
  end

  return list
end

local function drawVersion(grid: Grid, version: number)
  local rest = version

  for _ = 1, 12 do
    rest = bit32.bxor(rest * 2, bit32.rshift(rest, 11) * 0x1f25)
  end

  local bits = version * 4096 + rest

  for i = 0, 17 do
    local far, near = grid.size - 11 + i % 3, i // 3
    fix(grid, far, near, bit32.extract(bits, i) == 1)
    fix(grid, near, far, bit32.extract(bits, i) == 1)
  end
end

local function drawFormat(grid: Grid)
  local size = grid.size

  for i = 0, 14 do
    local isDark = bit32.extract(FORMAT, i) == 1
    -- Beside the mark at the top left it steps over the line of the clock.
    local near = if i < 6 then i elseif i < 8 then i + 1 else size - 15 + i
    local left = if i < 8 then size - 1 - i elseif i == 8 then 7 else 14 - i
    fix(grid, 8, near, isDark)
    fix(grid, left, 8, isDark)
  end

  fix(grid, 8, size - 8, true)
end

local function gridOf(version: number): Grid
  local size = version * 4 + 17
  local grid: Grid = { size = size, isDark = {}, isFixed = {} }

  for i = 0, size - 1 do
    fix(grid, 6, i, i % 2 == 0)
    fix(grid, i, 6, i % 2 == 0)
  end

  mark(grid, 3, 3, 4)
  mark(grid, size - 4, 3, 4)
  mark(grid, 3, size - 4, 4)

  local places = alignments(version, size)
  local last = #places

  for i, x in places do
    for j, y in places do
      if not ((i == 1 and (j == 1 or j == last)) or (i == last and j == 1)) then
        mark(grid, x, y, 2)
      end
    end
  end

  drawFormat(grid)

  if version >= 7 then
    drawVersion(grid, version)
  end

  return grid
end

-- Up and down in pairs of columns, from the right.
local function fill(grid: Grid, list: { number })
  local size = grid.size
  local place = 0

  for pair = 0, (size - 1) // 2 - 1 do
    local right = size - 1 - 2 * pair
    right = if right <= 6 then right - 1 else right

    for step = 0, size - 1 do
      local y = if pair % 2 == 0 then size - 1 - step else step

      for x = right, right - 1, -1 do
        local at = y * size + x

        if not grid.isFixed[at] then
          local value = list[place // 8 + 1] or 0
          local isDark = bit32.extract(value, 7 - place % 8) == 1
          grid.isDark[at] = isDark ~= ((x + y) % 2 == 0)
          place += 1
        end
      end
    end
  end
end

-- An image for a file, or nil when the text is longer than MOST. It is dark on white in every theme: that is what readers want.
function M.svg(text: string): string?
  local version = versionFor(#text)

  if version == nil then
    return nil
  end

  local grid = gridOf(version)
  fill(grid, woven(dataOf(text, version, capacity(version) - CORRECTION[version] * BLOCKS[version]), version))

  local side = grid.size + 2 * QUIET
  local parts = {
    `<svg xmlns="http://www.w3.org/2000/svg" width="{side * 8}" height="{side * 8}" viewBox="0 0 {side} {side}">`,
    `<rect width="{side}" height="{side}" fill="#fff"/><path d="`,
  }

  for y = 0, grid.size - 1 do
    for x = 0, grid.size - 1 do
      if grid.isDark[y * grid.size + x] then
        table.insert(parts, `M{x + QUIET} {y + QUIET}h1v1h-1z`)
      end
    end
  end

  table.insert(parts, `" shape-rendering="crispEdges"/></svg>`)

  return table.concat(parts)
end

return table.freeze(M)
