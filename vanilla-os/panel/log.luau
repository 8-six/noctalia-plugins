--!strict
-- The page with the whole log of an update: of the system, the apps or one subsystem.

local checklist = require("./checklist.luau")
local console = require("./console.luau")
local header = require("../shared/header.luau")
local keys = require("../lib/keys.luau")
local notice = require("./notice.luau")
local problem = require("../lib/problem.luau")
local progress = require("../lib/progress.luau")
local style = require("../ui/style.luau")

export type Source = { id: string, name: string, lines: { progress.Line }, problem: problem.Problem? }

local ROWS, LEAST_ROWS = 28, 8
local AROUND = 90 -- the header and the choice of a log
local NOTICE = 180 -- a problem and its button

local M = { SYSTEM = "system", APPS = "apps" }

local function plain(lines: { string }): { progress.Line }
  local list: { progress.Line } = {}

  for i, line in lines do
    list[i] = { time = nil, text = line }
  end

  return list
end

function M.sources(data: checklist.Data, told: keys.Progress): { Source }
  local sources: { Source } = {}

  if told.system then
    table.insert(
      sources,
      { id = M.SYSTEM, name = noctalia.tr("system.title"), lines = told.system.lines, problem = data.current.problem }
    )
  end

  local apps = told.logs[M.APPS]

  if apps then
    table.insert(sources, {
      id = M.APPS,
      name = noctalia.tr("areas.apps"),
      lines = plain(apps),
      problem = if data.apps then data.apps.problem else nil,
    })
  end

  for _, current in data.containers do
    local lines = told.logs[current.id]

    if lines then
      local name = if current.subsystem then current.subsystem.name else noctalia.tr("container.title")
      table.insert(sources, { id = current.id, name = name, lines = plain(lines), problem = current.problem })
    end
  end

  return sources
end

local function copy(source: Source)
  local lines: { string } = {}

  for i, line in source.lines do
    lines[i] = if line.time then `{line.time} {line.text}` else line.text
  end

  noctalia.copyToClipboard(table.concat(lines, "\n"), "text/plain;charset=utf-8")
end

-- `room` is the height that the screen has for the panel.
function M.page(
  sources: { Source },
  shown: string,
  width: number,
  room: number,
  root: string,
  onShow: (string) -> (),
  onRetry: (string) -> (),
  onBack: () -> ()
): { UiNode }
  local names: { string } = {}
  local index = 1

  for i, source in sources do
    names[i] = source.name
    index = if source.id == shown then i else index
  end

  local source: Source? = sources[index]
  local buttons = {
    header.button("copy", "copy", noctalia.tr("log.copy"), function()
      if source then
        copy(source)
      end
    end, source ~= nil),
  }
  local children = { header.page(noctalia.tr("log.title"), onBack, buttons) }

  if #sources > 1 then
    table.insert(
      children,
      ui.select({
        key = "source",
        options = names,
        selectedIndex = index - 1,
        onChange = function(picked)
          local other = sources[(tonumber(picked) or 0) + 1]

          if other then
            onShow(other.id)
          end
        end,
      })
    )
  end

  local around = AROUND

  if source and source.problem then
    around += NOTICE
    table.insert(children, notice.problem(source.problem, width, root, true))
  end

  local rows = ROWS

  while rows > LEAST_ROWS and console.height(rows) + around > room do
    rows -= 1
  end

  table.insert(children, console.draw(`log:{shown}`, if source then source.lines else {}, width, rows))

  -- Nothing changes what an unknown package manager is.
  if source and source.problem and source.problem.cause ~= "manager" then
    table.insert(
      children,
      ui.button({
        key = "retry",
        text = noctalia.tr("action.retry"),
        glyph = "download",
        fontSize = style.TYPE.caption,
        variant = "primary",
        controlSize = "sm",
        contentAlign = "center",
        onClick = function()
          onRetry(source.id)
        end,
      })
    )
  end

  return children
end

return table.freeze(M)
