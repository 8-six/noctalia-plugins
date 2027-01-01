--!strict
-- The alert rules of Grafana, as /api/prometheus/grafana/api/v1/rules tells them, and which card each one watches.

local types = require("./types.luau")
local util = require("./util.luau")

type Alert = types.Alert
type Card = types.Card

local asTable, asText = util.asTable, util.asText

local DASHBOARD, PANEL = "__dashboardUid__", "__panelId__"
local STATES: { [string]: types.AlertState? } = { firing = "firing", pending = "pending" }
local SEVERITY_LABELS = table.freeze({ "severity", "priority", "level" })
local MILD: { [string]: boolean? } = { warning = true, warn = true, info = true, low = true, medium = true }
-- Labels that say what the title or the icon already do.
local KNOWN_LABELS: { [string]: boolean? } = { alertname = true, grafana_folder = true }
local MOMENT = "^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)%.?%d*(.*)$"
local MINUTE, HOUR, SECOND_MS = 60, 3600, 1000

-- A rule can have thousands of instances, and a few are enough to say what it is about.
local M = { MOST_INSTANCES = 20 }

-- "2026-12-31T16:03:00.5-03:00" in ms, or nil. Grafana writes the year 1 for "never".
function M.moment(value: any): number?
  local year, month, day, hour, min, sec, zone = string.match(tostring(value), MOMENT)

  if year == nil or tonumber(year) == 1 then
    return nil
  end

  local sign, hours, minutes = string.match(zone or "", "^([+-])(%d%d):(%d%d)$")
  local offset = (tonumber(hours) or 0) * HOUR + (tonumber(minutes) or 0) * MINUTE
  local utc = os.time({
    year = tonumber(year) :: number,
    month = tonumber(month) :: number,
    day = tonumber(day) :: number,
    hour = tonumber(hour) :: number,
    min = tonumber(min) :: number,
    sec = tonumber(sec) :: number,
  })

  return (if sign == "+" then utc - offset else utc + offset) * SECOND_MS
end

local function isMild(labels: any): boolean
  for _, name in SEVERITY_LABELS do
    local value = asText(labels[name])

    if value then
      return MILD[string.lower(value)] == true
    end
  end

  return false
end

-- The labels that tell this alert from the others, as "name=value" in the order of their names.
local function shownLabels(labels: any): { string }
  local shown: { string } = {}

  for name, value in labels do
    if not KNOWN_LABELS[name] and string.sub(name, 1, 2) ~= "__" then
      table.insert(shown, `{name}={value}`)
    end
  end

  table.sort(shown)

  return shown
end

-- What an instance is about: the values that the rule itself does not have.
local function subjectOf(instance: any, rule: any): string?
  local values: { string } = {}

  for name, value in asTable(instance.labels) do
    if asTable(rule.labels)[name] == nil and not KNOWN_LABELS[name] and string.sub(name, 1, 2) ~= "__" then
      table.insert(values, tostring(value))
    end
  end

  table.sort(values)

  return if #values > 0 then table.concat(values, " · ") else nil
end

-- The instances in the state of the rule. Grafana says "Alerting", and "Alerting (NoData)" when the data is gone.
local function instancesOf(rule: any, state: types.AlertState): { any }
  local list: { any } = {}
  local wanted = if state == "firing" then "alerting" else "pending"

  for _, instance in asTable(rule.alerts) do
    local name = string.lower(tostring(asTable(instance).state))

    if string.sub(name, 1, #wanted) == wanted or name == state then
      table.insert(list, instance)
    end
  end

  return list
end

local function earliest(instances: { any }): number?
  local first: number? = nil

  for _, instance in instances do
    local at = M.moment(instance.activeAt)
    first = if at and (first == nil or at < first) then at else first
  end

  return first
end

local function annotation(rule: any, instance: any, name: string): string?
  return asText(asTable(asTable(instance).annotations)[name]) or asText(asTable(rule.annotations)[name])
end

local function read(connection: string, group: any, rule: any, state: types.AlertState): Alert
  local instances = instancesOf(rule, state)
  local first = instances[1]
  local name = asText(rule.name) or "?"
  local folder, groupName = asText(group.file) or "", asText(group.name) or ""
  local uid = asText(rule.uid)
  local labels = asTable(if first then first.labels else rule.labels)

  return {
    id = `{connection}/{uid or `{folder}/{groupName}/{name}`}`,
    connection = connection,
    uid = uid,
    name = name,
    state = state,
    isMild = isMild(labels),
    count = math.max(#instances, 1),
    subject = if first then subjectOf(first, rule) else nil,
    since = earliest(instances) or M.moment(rule.activeAt),
    summary = annotation(rule, first, "summary") or annotation(rule, first, "description"),
    place = `{folder} / {groupName}`,
    labels = shownLabels(labels),
    dashboardUid = annotation(rule, first, DASHBOARD),
    panelId = tonumber(annotation(rule, first, PANEL)),
  }
end

-- Firing before pending, the serious before the mild, the new before the old.
local function isBefore(a: Alert, b: Alert): boolean
  if a.state ~= b.state then
    return a.state == "firing"
  end

  if a.isMild ~= b.isMild then
    return b.isMild
  end

  if a.since ~= b.since then
    return (a.since or 0) > (b.since or 0)
  end

  return a.id < b.id
end

function M.sort(list: { Alert })
  table.sort(list, isBefore)
end

-- The rules that fire or wait, and how many are normal. nil when the answer is not a list of rules.
function M.parse(connection: string, answer: any): ({ Alert }?, number)
  local groups = asTable(asTable(answer).data).groups
  local list: { Alert } = {}
  local normal = 0

  if type(groups) ~= "table" then
    return nil, 0
  end

  for _, group in groups do
    for _, rule in asTable(asTable(group).rules) do
      local state = STATES[tostring(asTable(rule).state)]

      if state then
        table.insert(list, read(connection, group, rule, state))
      elseif asTable(rule).type == "alerting" then
        normal += 1
      end
    end
  end

  return list, normal
end

function M.count(alerts: types.Alerts?, state: types.AlertState): number
  local count = 0

  for _, alert in if alerts then alerts.list else {} do
    count += if alert.state == state then 1 else 0
  end

  return count
end

-- The card that shows the panel the alert was made from.
function M.cardOf(alert: Alert, cards: { Card }): Card?
  if alert.dashboardUid == nil or alert.panelId == nil then
    return nil
  end

  for _, card in cards do
    local source = card.source

    if card.connection == alert.connection and source.uid == alert.dashboardUid and source.panelId == alert.panelId then
      return card
    end
  end

  return nil
end

-- The first firing alert of each card, by its id. The list is sorted, so the first is the worst.
function M.byCard(alerts: types.Alerts?, cards: { Card }): { [string]: Alert? }
  local found: { [string]: Alert? } = {}

  for _, alert in if alerts then alerts.list else {} do
    local card = if alert.state == "firing" then M.cardOf(alert, cards) else nil

    if card and found[card.id] == nil then
      found[card.id] = alert
    end
  end

  return found
end

-- Only the alerts that watch one of these cards.
function M.about(alerts: types.Alerts?, all: { Card }, cards: { Card }): types.Alerts?
  if alerts == nil then
    return nil
  end

  local some = table.clone(alerts)
  some.list = {}

  for _, alert in alerts.list do
    local card = M.cardOf(alert, all)

    if card and table.find(cards, card) then
      table.insert(some.list, alert)
    end
  end

  return some
end

-- Where Grafana shows it. Older versions do not give the id of the rule, so the list is searched by its name.
function M.link(alert: Alert, base: string): string
  local root = string.gsub(base, "/+$", "")

  if alert.uid then
    return `{root}/alerting/grafana/{util.encodeUrl(alert.uid)}/view`
  end

  return `{root}/alerting/list?search={util.encodeUrl(`rule:"{alert.name}"`)}`
end

-- What began and what ended between two readings, by the ids that fire.
function M.changes(before: { [string]: Alert? }, list: { Alert }): ({ Alert }, { Alert })
  local began: { Alert } = {}
  local isFiring: { [string]: boolean? } = {}

  for _, alert in list do
    if alert.state == "firing" then
      isFiring[alert.id] = true

      if before[alert.id] == nil then
        table.insert(began, alert)
      end
    end
  end

  local ended: { Alert } = {}

  for id, alert in before do
    if alert and not isFiring[id] then
      table.insert(ended, alert)
    end
  end

  return began, ended
end

return table.freeze(M)
