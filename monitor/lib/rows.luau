--!strict
-- The rows of the list: one per process or one per app, with the filter and the order.

local process = require("./process.luau")

type Process = process.Process

export type Row = {
  id: string,
  name: string,
  app: string,
  user: string,
  threads: number,
  memory: number,
  cpu: number,
  pid: number?, -- of a process alone
  command: string?, -- of a process alone
  processes: { Process },
  isChild: boolean?, -- a process under the row of its app
  isBackground: boolean?, -- of an app without a window, in the tree
}

export type Order = { column: Column, isDescending: boolean }
export type Column = "name" | "pid" | "user" | "threads" | "memory" | "cpu"

local M = {}

function M.byProcess(processes: { Process }): { Row }
  local rows: { Row } = {}

  for i, current in processes do
    rows[i] = {
      id = tostring(current.pid),
      name = current.name,
      app = current.app,
      user = current.user,
      threads = current.threads,
      memory = current.memory,
      cpu = current.cpu,
      pid = current.pid,
      command = current.command,
      processes = { current },
    }
  end

  return rows
end

function M.byApp(processes: { Process }): { Row }
  local rows: { Row } = {}
  local rowByApp: { [string]: Row? } = {}

  for _, current in processes do
    local row = rowByApp[current.app]

    if row then
      row.threads += current.threads
      row.memory += current.memory
      row.cpu += current.cpu
      table.insert(row.processes, current)
    else
      local added: Row = {
        id = current.app,
        name = current.app,
        app = current.app,
        user = current.user,
        threads = current.threads,
        memory = current.memory,
        cpu = current.cpu,
        processes = { current },
      }
      rowByApp[current.app] = added
      table.insert(rows, added)
    end
  end

  return rows
end

-- The rows with `query` in any of their texts, in any case.
function M.matching(rows: { Row }, query: string): { Row }
  if query == "" then
    return rows
  end

  local wanted = string.lower(query)
  local found: { Row } = {}

  for _, row in rows do
    local text = string.lower(`{row.name} {row.app} {row.pid or ""} {row.user} {row.command or ""}`)

    if string.find(text, wanted, 1, true) then
      table.insert(found, row)
    end
  end

  return found
end

local function value(row: Row, column: Column): string | number
  if column == "name" then
    return string.lower(row.name)
  elseif column == "user" then
    return string.lower(row.user)
  elseif column == "pid" then
    return row.pid or 0
  elseif column == "threads" then
    return row.threads
  elseif column == "memory" then
    return row.memory
  end

  return row.cpu
end

-- A new list. Equal rows keep the order of their pids, so that they do not trade places at every sample.
function M.sorted(rows: { Row }, column: Column, isDescending: boolean): { Row }
  local sorted = table.clone(rows)
  local valueById: { [string]: number } = {}

  for _, row in rows do
    -- Or all of them are strings, which compare the same way: a column has one type.
    valueById[row.id] = value(row, column) :: any
  end

  table.sort(sorted, function(a: Row, b: Row)
    local x, y = valueById[a.id], valueById[b.id]

    if x == y then
      return if a.pid and b.pid then a.pid < b.pid else a.id < b.id
    end

    return if isDescending then x > y else x < y
  end)

  return sorted
end

-- The apps that `hasWindow` knows, then the others, each with its processes below it when it is in `open`.
function M.tree(
  sorted: { Row },
  order: Order,
  open: { [string]: boolean? },
  hasWindow: (app: string) -> boolean
): { Row }
  local tree: { Row }, background: { Row } = {}, {}

  for _, row in sorted do
    local isBackground = not hasWindow(row.app)
    local part = if isBackground then background else tree
    row.isBackground = isBackground
    table.insert(part, row)

    if not open[row.id] or #row.processes < 2 then
      continue
    end

    for _, child in M.sorted(M.byProcess(row.processes), order.column, order.isDescending) do
      child.isChild, child.isBackground = true, isBackground
      table.insert(part, child)
    end
  end

  return table.move(background, 1, #background, #tree + 1, tree)
end

return table.freeze(M)
