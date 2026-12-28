--!strict
-- The columns of the list beside the name, which always comes first: their order, and which of them are hidden.

export type Id = "pid" | "user" | "threads" | "memory" | "cpu"
export type Choice = { order: { Id }, hidden: { [string]: boolean? } }

local IDS: { Id } = { "pid", "user", "threads", "memory", "cpu" }
local LEAVING: { Id } = { "threads", "user", "pid", "memory", "cpu" } -- the first to go when there is no room

local M = { IDS = IDS }

-- `hidden` are the ids that a design starts without.
function M.usual(hidden: { Id }): Choice
  local choice: Choice = { order = table.clone(IDS), hidden = {} }

  for _, id in hidden do
    choice.hidden[id] = true
  end

  return choice
end

-- Every id once, whatever the file says. nil when it says nothing.
function M.normalize(raw: any): Choice?
  if type(raw) ~= "table" then
    return nil
  end

  local choice: Choice = { order = {}, hidden = {} }

  for _, id in if type(raw.order) == "table" then raw.order else {} do
    if table.find(IDS, id) and not table.find(choice.order, id) then
      table.insert(choice.order, id)
    end
  end

  for _, id in IDS do
    if not table.find(choice.order, id) then
      table.insert(choice.order, id)
    end

    if type(raw.hidden) == "table" and raw.hidden[id] == true then
      choice.hidden[id] = true
    end
  end

  return choice
end

function M.shown(choice: Choice): { Id }
  local shown: { Id } = {}

  for _, id in choice.order do
    if not choice.hidden[id] then
      table.insert(shown, id)
    end
  end

  return shown
end

-- The ids that fit in `room`, in the same order.
function M.fitting(ids: { Id }, widthOf: (id: Id) -> number, room: number): { Id }
  local kept, used = table.clone(ids), 0

  for _, id in ids do
    used += widthOf(id)
  end

  for _, id in LEAVING do
    local index = table.find(kept, id)

    if used <= room then
      break
    elseif index then
      table.remove(kept, index)
      used -= widthOf(id)
    end
  end

  return kept
end

function M.toggled(choice: Choice, id: Id): Choice
  local hidden = table.clone(choice.hidden)
  hidden[id] = if hidden[id] then nil else true

  return { order = choice.order, hidden = hidden }
end

-- `ids` are some of the columns in their new order. The others keep their places.
function M.reordered(choice: Choice, ids: { Id }): Choice
  local order: { Id } = {}
  local taken = 0

  for i, id in choice.order do
    if table.find(ids, id) then
      taken += 1
      order[i] = ids[taken]
    else
      order[i] = id
    end
  end

  return { order = order, hidden = choice.hidden }
end

-- `ids` with one of them at another index, inside the list.
function M.moved(ids: { Id }, id: Id, index: number): { Id }
  local order: { Id } = {}

  for _, other in ids do
    if other ~= id then
      table.insert(order, other)
    end
  end

  table.insert(order, math.clamp(index, 1, #order + 1), id)

  return order
end

-- Where a column goes when its left edge is `left` pixels into the columns: past each one whose middle it crossed.
function M.indexAt(ids: { Id }, id: Id, widthOf: (id: Id) -> number, left: number): number
  local index, x = 1, 0

  for _, other in ids do
    if other == id then
      continue
    elseif left <= x + widthOf(other) / 2 then
      break
    end

    x += widthOf(other)
    index += 1
  end

  return index
end

return table.freeze(M)
