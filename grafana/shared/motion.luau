--!strict
-- Springs by key. Callers read values while they draw and call `tick` once per frame.
-- "Effect" springs (opacity, color, numbers) stop at the target and never pass it.

export type Spec = { damping: number, stiffness: number, isEffect: boolean }
export type Animator = { isEnabled: boolean, speed: number, springs: { [string]: Spring? } }

type Spring = {
  value: number,
  velocity: number,
  target: number,
  span: number, -- length of the current move, for the rest tolerance
  delayMs: number,
  spec: Spec,
  isUsed: boolean,
}

local STEP_SECONDS = 1 / 240 -- fixed step, so the curve does not depend on the frame rate
local MAX_FRAME_SECONDS = 0.064 -- a long frame is a pause, not a jump
local REST_FRACTION = 0.002
local REST_VELOCITY = 20
local MIN_SPEED, MAX_SPEED = 0.1, 10

local function effect(stiffness: number): Spec
  return { damping = 1, stiffness = stiffness, isEffect = true }
end

local function spatial(damping: number, stiffness: number): Spec
  return { damping = damping, stiffness = stiffness, isEffect = false }
end

local M = {
  FAST_EFFECT = effect(1600),
  EFFECT = effect(500),
  SLOW_EFFECT = effect(120), -- counters
  REVEAL = effect(32), -- charts drawing themselves
  FAST_SPATIAL = spatial(0.85, 900),
  SPATIAL = spatial(0.85, 420),
}

function M.new(): Animator
  return { isEnabled = true, speed = 1, springs = {} }
end

-- Follows shell.animation.enabled and shell.animation.speed.
function M.readShell(animator: Animator)
  animator.isEnabled = noctalia.getSetting("shell.animation.enabled") ~= false
  local speed = tonumber(noctalia.getSetting("shell.animation.speed")) or 1
  animator.speed = if speed > 0 then math.clamp(speed, MIN_SPEED, MAX_SPEED) else 1
end

local function aim(animator: Animator, spring: Spring, target: number, spec: Spec, delayMs: number)
  spring.spec, spring.target, spring.delayMs = spec, target, delayMs
  spring.span = math.abs(target - spring.value)

  if not animator.isEnabled then
    spring.value, spring.velocity = target, 0
  end
end

-- The current value on its way to `target`. A key seen for the first time is already there.
function M.value(animator: Animator, key: string, target: number, spec: Spec): number
  local spring = animator.springs[key]

  if spring == nil then
    return M.enter(animator, key, target, target, spec)
  end

  if spring.target ~= target then
    aim(animator, spring, target, spec, 0)
  end

  spring.isUsed = true

  return spring.value
end

-- Starts (again) at `start` and heads for `target`, after an optional delay.
function M.enter(animator: Animator, key: string, start: number, target: number, spec: Spec, delayMs: number?): number
  local spring: Spring = {
    value = start,
    velocity = 0,
    target = target,
    span = 0,
    delayMs = 0,
    spec = spec,
    isUsed = true,
  }
  animator.springs[key] = spring
  aim(animator, spring, target, spec, delayMs or 0)

  return spring.value
end

function M.has(animator: Animator, key: string): boolean
  return animator.springs[key] ~= nil
end

local function isMoving(spring: Spring): boolean
  return spring.value ~= spring.target or spring.velocity ~= 0
end

local function step(spring: Spring, seconds: number)
  local spec = spring.spec
  local offset = spring.value - spring.target
  local drag = 2 * spec.damping * math.sqrt(spec.stiffness)
  spring.velocity += (-spec.stiffness * offset - drag * spring.velocity) * seconds
  spring.value += spring.velocity * seconds

  if spec.isEffect and offset ~= 0 and (spring.value - spring.target) * offset <= 0 then
    spring.value, spring.velocity = spring.target, 0
  end
end

local function advance(spring: Spring, seconds: number)
  local left = seconds

  while left > 0 do
    step(spring, math.min(STEP_SECONDS, left))
    left -= STEP_SECONDS
  end

  local tolerance = math.max(spring.span * REST_FRACTION, 1e-9)

  if math.abs(spring.value - spring.target) <= tolerance and math.abs(spring.velocity) <= tolerance * REST_VELOCITY then
    spring.value, spring.velocity = spring.target, 0
  end
end

-- Moves every spring by one frame. Returns true when something moved, so that the frame in which a
-- value lands is drawn too.
function M.tick(animator: Animator, deltaMs: number): boolean
  local seconds = math.clamp(deltaMs / 1000, 0, MAX_FRAME_SECONDS) * animator.speed
  local hasMoved = false

  for _, spring in animator.springs do
    if not isMoving(spring) then
      continue
    end

    if spring.delayMs > 0 then
      spring.delayMs -= seconds * 1000
    else
      advance(spring, seconds)
    end

    hasMoved = true
  end

  return hasMoved
end

function M.isActive(animator: Animator): boolean
  for _, spring in animator.springs do
    if isMoving(spring) then
      return true
    end
  end

  return false
end

-- Is any spring whose key starts with `prefix` moving?
function M.isActiveFor(animator: Animator, prefix: string): boolean
  for key, spring in animator.springs do
    if isMoving(spring) and string.sub(key, 1, #prefix) == prefix then
      return true
    end
  end

  return false
end

-- Forgets springs whose key starts with `prefix`, so the next draw starts over.
function M.forget(animator: Animator, prefix: string)
  for key in animator.springs do
    if string.sub(key, 1, #prefix) == prefix then
      animator.springs[key] = nil
    end
  end
end

return table.freeze(M)
