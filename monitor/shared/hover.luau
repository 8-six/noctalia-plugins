--!strict
-- The card under the pointer. The host tells one control at a time, and the area that drags a card keeps that to itself.
-- So the area comes only once the pointer is in the card, inside a rim that still hears it leave.

local motion = require("./motion.luau")

export type Hover = {
  id: string?,
  isAsking: boolean, -- the area steps aside, so that a pointer that is still there reports again
  answeredAt: number?, -- until the leave that the area causes when it comes back
  animator: motion.Animator,
  invalidate: () -> (),
}

local RIM = 6
local SWAP_MS = 1000 -- the longest that a slow frame delays that leave
local WAIT_MS = 120 -- for an answer, before the buttons fade

local M = { RIM = RIM }

local function keyOf(id: string): string
  return `hover:{id}`
end

function M.new(animator: motion.Animator, invalidate: () -> ()): Hover
  return { isAsking = false, animator = animator, invalidate = invalidate }
end

function M.clear(self: Hover)
  if self.id then
    self.id, self.isAsking = nil, false
    self.invalidate()
  end
end

function M.enter(self: Hover, id: string)
  if self.id == id and not self.isAsking then
    return
  end

  self.id, self.isAsking, self.answeredAt = id, false, noctalia.nowMs()
  self.invalidate()
end

-- Finds out whether the pointer is still in the card.
function M.ask(self: Hover, id: string)
  if self.id ~= id or self.isAsking then
    return
  end

  self.isAsking = true
  local key = keyOf(id)
  local shown = motion.value(self.animator, key, 1, motion.EFFECT)
  motion.enter(self.animator, key, shown, 0, motion.EFFECT, WAIT_MS)
  self.invalidate()
end

function M.leave(self: Hover, id: string)
  local answeredAt = self.answeredAt
  self.answeredAt = nil

  if answeredAt == nil or noctalia.nowMs() - answeredAt > SWAP_MS then
    M.ask(self, id)
  end
end

-- Does the area that drags belong over the card now?
function M.isIn(self: Hover, id: string): boolean
  return self.id == id and not self.isAsking
end

-- How much of its buttons a card shows, from 0 to 1.
function M.opacity(self: Hover, id: string): number
  local target = if M.isIn(self, id) then 1 else 0
  local key = keyOf(id)

  if target == 1 and not motion.has(self.animator, key) then
    return motion.enter(self.animator, key, 0, 1, motion.EFFECT)
  end

  return motion.value(self.animator, key, target, motion.EFFECT)
end

return table.freeze(M)
