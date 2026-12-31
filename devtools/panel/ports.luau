--!strict
-- The page of the ports: the addresses of this computer, what it has open, and who talks to whom.

local computers = require("../lib/computer.luau")
local containers = require("../lib/containers.luau")
local kit = require("../ui/kit.luau")
local rows = require("../ui/rows.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local NAME = 84 -- of a fact
local PORT, PROGRAM, COUNT = 48, 116, 40
local GIGABIT = 1000
local PORTS_SHARE = 0.62 -- of what the facts leave
local LEAST = 80

local M = {}

local function speedOf(interface: computers.Interface): string?
  local speed = interface.speed

  if speed == nil then
    return nil
  end

  return if speed >= GIGABIT then `{speed / GIGABIT} Gb/s` else `{speed} Mb/s`
end

local function factsOf(view: views.View, computer: computers.Computer): { kit.Fact }
  local facts: { kit.Fact } = {}

  if view.session.address then
    table.insert(facts, { name = noctalia.tr("ports.outside"), value = view.session.address })
  end

  for i, interface in computer.interfaces do
    local router = if i == 1 and computer.gateway
      then noctalia.tr("ports.gateway", { address = computer.gateway })
      else nil
    table.insert(facts, { name = interface.name, value = interface.address, detail = router or speedOf(interface) })
  end

  if #computer.servers > 0 then
    table.insert(facts, { name = "DNS", value = table.concat(computer.servers, ", ") })
  end

  return facts
end

local function idOf(port: computers.Port): string
  return `{port.protocol} {port.number} {port.pid}`
end

local function actions(view: views.View, port: computers.Port): rows.Item
  local address = `localhost:{port.number}`
  local isSure = view.state.isEnding
  local buttons: { UiNode } = {}

  if port.protocol == "tcp" then
    table.insert(
      buttons,
      kit.button({
        key = "open",
        text = noctalia.tr("ports.open"),
        onClick = function()
          noctalia.runAsync({ "xdg-open", `http://{address}` })
        end,
      })
    )
  end

  table.insert(
    buttons,
    kit.button({
      key = "copy",
      text = noctalia.tr("ports.copy"),
      onClick = function()
        noctalia.copyToClipboard(address, "text/plain")
      end,
    })
  )

  if port.pid ~= "" then
    table.insert(
      buttons,
      kit.button({
        key = "end",
        text = noctalia.tr(if isSure then "ports.sure" else "ports.end"),
        variant = if isSure then "destructive" else "outline",
        onClick = function()
          if isSure then
            view.send("finish", `{port.pid} {port.program}`)
          end

          view.update(function(state)
            state.isEnding = not isSure
          end)
        end,
      })
    )
  end

  return rows.item(`actions:{idOf(port)}`, style.CONTROL.sm + style.SPACE.sm, buttons, false)
end

-- `holders` has the names of the containers by their ports.
local function item(
  view: views.View,
  port: computers.Port,
  columns: { rows.Column },
  holders: { [number]: string }
): rows.Item
  local id = idOf(port)
  local isChosen = view.state.port == id
  local container = if port.protocol == "tcp" then holders[port.number] else nil
  local details: { string } = {}
  local program: rows.Cell = {
    words = if port.program == ""
      then noctalia.tr(if container then "ports.container" else "ports.other")
      else port.program,
    color = if port.program == "" then "on_surface_variant" else nil,
  }

  if container then
    table.insert(details, container)
  elseif port.detail ~= "" then
    table.insert(details, port.detail)
  end

  if port.protocol ~= "tcp" then
    table.insert(details, "UDP")
  end

  if port.isReachable then
    table.insert(details, noctalia.tr("ports.reachable"))
  end

  return rows.row(
    `port:{id}`,
    columns,
    { { words = tostring(port.number) }, program, { words = table.concat(details, ", ") } },
    isChosen,
    function()
      view.update(function(state)
        state.port, state.isEnding = if isChosen then nil else id, false
      end)
    end
  )
end

local function portItems(view: views.View, computer: computers.Computer): { rows.Item }
  local columns =
    rows.fit({ { width = PORT, isMono = true }, { width = PROGRAM }, { width = 0, isQuiet = true } }, view.width)
  local holders = containers.byPort(view.session.containers)
  local items: { rows.Item } = {}

  for _, port in computer.ports do
    table.insert(items, item(view, port, columns, holders))

    if view.state.port == idOf(port) then
      table.insert(items, actions(view, port))
    end
  end

  if #items == 0 then
    items[1] = rows.words("none", noctalia.tr("ports.none"), view.width)
  end

  return items
end

local function talkers(view: views.View, computer: computers.Computer): { rows.Item }
  local columns = rows.fit({ { width = 0 }, { width = COUNT, isEnd = true, isQuiet = true } }, view.width)
  local addresses = rows.fit(
    { { width = 0, isMono = true, isQuiet = true }, { width = COUNT, isEnd = true, isQuiet = true } },
    view.width
  )
  local items: { rows.Item } = {}

  for _, talker in computer.talkers do
    local isChosen = view.state.talker == talker.program
    local name = if talker.program == "" then noctalia.tr("ports.other") else talker.program

    table.insert(
      items,
      rows.row(
        `talker:{talker.program}`,
        columns,
        { { words = name }, { words = tostring(talker.count) } },
        isChosen,
        function()
          view.update(function(state)
            state.talker = if isChosen then nil else talker.program
          end)
        end
      )
    )

    for _, remote in if isChosen then talker.remotes else {} do
      table.insert(
        items,
        rows.row(
          `remote:{remote.address}`,
          addresses,
          { { words = remote.address }, { words = tostring(remote.count) } },
          false
        )
      )
    end
  end

  return items
end

function M.draw(view: views.View): { views.Part }
  local computer = view.session.computer

  if computer == nil then
    return { { key = "waiting", children = { kit.note("words", noctalia.tr("ports.looking"), view.width) } } }
  end

  local facts = factsOf(view, computer)
  local open, talking = portItems(view, computer), talkers(view, computer)
  local titles = 2 * (style.text(style.TYPE.header) + style.GAP.icon)
  local rest = view.height - kit.factsHeight(#facts) - 2 * view.between - titles
  local below = math.min(rows.heightOf(talking), rest * (1 - PORTS_SHARE) // 1)
  local parts: { views.Part } = {
    { key = "network", children = { kit.facts("facts", view.width, NAME, facts) } },
    {
      key = "ports",
      children = {
        kit.title(noctalia.tr("ports.title"), view.width),
        rows.list("list", view.width, math.max(LEAST, rest - below), open),
      },
      gap = style.GAP.icon,
    },
  }

  if #talking > 0 then
    parts[3] = {
      key = "connections",
      children = {
        kit.title(noctalia.tr("ports.connections"), view.width),
        rows.list("list", view.width, math.max(LEAST, below), talking),
      },
      gap = style.GAP.icon,
    }
  end

  return parts
end

return table.freeze(M)
