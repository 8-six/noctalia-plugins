--!strict
-- MD5, SHA-1 and SHA-256, to compare a text with a hash without handing it to a program.

local band, bxor, bnot, bor = bit32.band, bit32.bxor, bit32.bnot, bit32.bor
local lrotate, rrotate, rshift = bit32.lrotate, bit32.rrotate, bit32.rshift

local BLOCK, LENGTH = 64, 8
local TURNS: { { number } } = { { 7, 12, 17, 22 }, { 5, 9, 14, 20 }, { 4, 11, 16, 23 }, { 6, 10, 15, 21 } }

local sines: { number } = {}
local cubes: { number } = {}
local squares: { number } = {}

for i = 1, 64 do
  sines[i] = math.floor(math.abs(math.sin(i)) * 2 ^ 32)
end

-- What stands after the point in the roots of the first primes. SHA-256 is made of them.
local function isPrime(number: number): boolean
  for i = 2, math.floor(math.sqrt(number)) do
    if number % i == 0 then
      return false
    end
  end

  return true
end

local function fraction(root: number): number
  return math.floor(root % 1 * 2 ^ 32)
end

local candidate = 2

while #cubes < 64 do
  if isPrime(candidate) then
    table.insert(squares, fraction(math.sqrt(candidate)))
    table.insert(cubes, fraction(candidate ^ (1 / 3)))
  end

  candidate += 1
end

local M = {}

-- The text, a bit, zeros, and the length of the text in bits at the end of a block.
local function padded(text: string, isBig: boolean): buffer
  local size = math.ceil((#text + 1 + LENGTH) / BLOCK) * BLOCK
  local bytes = buffer.create(size)
  buffer.writestring(bytes, 0, text)
  buffer.writeu8(bytes, #text, 0x80)
  local bits = #text * 8
  local low, high = bits % 2 ^ 32, bits // 2 ^ 32

  if isBig then
    buffer.writeu32(bytes, size - 8, bit32.byteswap(high))
    buffer.writeu32(bytes, size - 4, bit32.byteswap(low))
  else
    buffer.writeu32(bytes, size - 8, low)
    buffer.writeu32(bytes, size - 4, high)
  end

  return bytes
end

local function hex(words: { number }): string
  local parts: { string } = {}

  for i, word in words do
    parts[i] = string.format("%08x", word)
  end

  return table.concat(parts)
end

-- What a step of MD5 mixes in, and the word it reads.
local function mixed(step: number, b: number, c: number, d: number): (number, number)
  if step < 16 then
    return bor(band(b, c), band(bnot(b), d)), step
  elseif step < 32 then
    return bor(band(d, b), band(bnot(d), c)), (5 * step + 1) % 16
  elseif step < 48 then
    return bxor(b, c, d), (3 * step + 5) % 16
  end

  return bxor(c, bor(b, bnot(d))), 7 * step % 16
end

function M.md5(text: string): string
  local bytes = padded(text, false)
  local state: { number } = { 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476 }

  for block = 0, buffer.len(bytes) - 1, BLOCK do
    local a, b, c, d = table.unpack(state)

    for step = 0, 63 do
      local mix, word = mixed(step, b, c, d)
      local sum = a + mix + sines[step + 1] + buffer.readu32(bytes, block + word * 4)
      local turned = lrotate(band(sum, 0xffffffff), TURNS[step // 16 + 1][step % 4 + 1])
      a, d, c = d, c, b
      b = band(b + turned, 0xffffffff)
    end

    for i, value in { a, b, c, d } do
      state[i] = band(state[i] + value, 0xffffffff)
    end
  end

  for i, word in state do
    state[i] = bit32.byteswap(word)
  end

  return hex(state)
end

local function choice(step: number, b: number, c: number, d: number): (number, number)
  if step <= 20 then
    return bor(band(b, c), band(bnot(b), d)), 0x5a827999
  elseif step <= 40 then
    return bxor(b, c, d), 0x6ed9eba1
  elseif step <= 60 then
    return bor(band(b, c), band(b, d), band(c, d)), 0x8f1bbcdc
  end

  return bxor(b, c, d), 0xca62c1d6
end

function M.sha1(text: string): string
  local bytes = padded(text, true)
  local state = { 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0 }
  local words: { number } = table.create(80, 0)

  for block = 0, buffer.len(bytes) - 1, BLOCK do
    for i = 1, 16 do
      words[i] = bit32.byteswap(buffer.readu32(bytes, block + (i - 1) * 4))
    end

    for i = 17, 80 do
      words[i] = lrotate(bxor(words[i - 3], words[i - 8], words[i - 14], words[i - 16]), 1)
    end

    local a, b, c, d, e = table.unpack(state)

    for step = 1, 80 do
      local mix, constant = choice(step, b, c, d)
      local sum = band(lrotate(a, 5) + mix + e + constant + words[step], 0xffffffff)
      e, d, c, b, a = d, c, lrotate(b, 30), a, sum
    end

    for i, value in { a, b, c, d, e } do
      state[i] = band(state[i] + value, 0xffffffff)
    end
  end

  return hex(state)
end

function M.sha256(text: string): string
  local bytes = padded(text, true)
  local state = table.move(squares, 1, 8, 1, {})
  local words: { number } = table.create(64, 0)

  for block = 0, buffer.len(bytes) - 1, BLOCK do
    for i = 1, 16 do
      words[i] = bit32.byteswap(buffer.readu32(bytes, block + (i - 1) * 4))
    end

    for i = 17, 64 do
      local near, far = words[i - 15], words[i - 2]
      local first = bxor(rrotate(near, 7), rrotate(near, 18), rshift(near, 3))
      local second = bxor(rrotate(far, 17), rrotate(far, 19), rshift(far, 10))
      words[i] = band(words[i - 16] + first + words[i - 7] + second, 0xffffffff)
    end

    local a, b, c, d, e, f, g, h = table.unpack(state)

    for step = 1, 64 do
      local turned = bxor(rrotate(e, 6), rrotate(e, 11), rrotate(e, 25))
      local one = h + turned + bxor(band(e, f), band(bnot(e), g)) + cubes[step] + words[step]
      local other = bxor(rrotate(a, 2), rrotate(a, 13), rrotate(a, 22)) + bxor(band(a, b), band(a, c), band(b, c))
      h, g, f, e, d, c, b, a = g, f, e, band(d + one, 0xffffffff), c, b, a, band(one + other, 0xffffffff)
    end

    for i, value in { a, b, c, d, e, f, g, h } do
      state[i] = band(state[i] + value, 0xffffffff)
    end
  end

  return hex(state)
end

return table.freeze(M)
