--!strict
-- The rules of Grafana, read into what the panel shows.

local testing = require("../../.tools/testing.luau")

local alerts = require("../lib/alerts.luau")
local limits = require("../lib/limits.luau")
local types = require("../lib/types.luau")

local check = testing.check

check("a moment in UTC", alerts.moment("2026-12-31T16:03:00Z"), 1798732980000)
check("a moment with a zone and a fraction", alerts.moment("2026-12-31T13:03:00.123456-03:00"), 1798732980000)
check("never", alerts.moment("0001-01-01T00:00:00Z"), nil)
check("not a moment", alerts.moment(nil), nil)

local answer = {
  data = {
    groups = {
      {
        name = "API",
        file = "Production",
        rules = {
          {
            type = "alerting",
            uid = "r-latency",
            name = "High latency",
            state = "firing",
            labels = { severity = "warning" },
            annotations = { summary = "Slow", __dashboardUid__ = "ops", __panelId__ = "1" },
            alerts = {
              {
                state = "Normal",
                labels = { alertname = "High latency", severity = "warning", service = "web" },
                activeAt = "2026-12-31T10:00:00Z",
              },
              {
                state = "Alerting",
                labels = { alertname = "High latency", severity = "warning", service = "api" },
                activeAt = "2026-12-31T16:03:00Z",
              },
            },
          },
          { type = "alerting", name = "Full disk", state = "inactive" },
          { type = "recording", name = "job:rate" },
        },
      },
      {
        name = "Queues",
        file = "Production",
        rules = {
          {
            type = "alerting",
            name = "Stuck queue",
            state = "firing",
            alerts = {
              { state = "Alerting (NoData)", labels = { queue = "exports" }, activeAt = "2026-12-31T16:12:00Z" },
              { state = "Alerting", labels = { queue = "email" }, activeAt = "2026-12-31T16:13:00Z" },
            },
          },
          { type = "alerting", name = "Memory", state = "pending", activeAt = "2026-12-31T16:14:00Z" },
        },
      },
    },
  },
}
local parsed, normal = alerts.parse("g-1", answer)
local list = parsed :: { types.Alert }
alerts.sort(list)

check("the serious first, then the mild, then what waits", { list[1].name, list[2].name, list[3].name }, {
  "Stuck queue",
  "High latency",
  "Memory",
})
check("recording rules are not alerts", normal, 1)
check("how many instances, since the first", { list[1].count, list[1].since }, { 2, 1798733520000 })
check("the subject is what the rule does not say", list[2].subject, "api")
check("the labels", list[2].labels, { "service=api", "severity=warning" })
check("a rule without instances still has its moment", { list[3].count, list[3].since }, { 1, 1798733640000 })
check("not an answer", (alerts.parse("g-1", { message = "x" })), nil)
check("no rules", { alerts.parse("g-1", { data = { groups = {} } }) }, { {}, 0 } :: { any })

local cards: any = {
  { id = "c-other", connection = "g-2", source = { uid = "ops", panelId = 1 } },
  { id = "c-latency", connection = "g-1", source = { uid = "ops", panelId = 1 } },
}
local all: types.Alerts = { list = list, normal = normal, problems = {} }
local card = alerts.cardOf(list[2], cards)
check("the card of the same panel and connection", if card then card.id else nil, "c-latency")
check("an alert without a panel", alerts.cardOf(list[1], cards), nil)
check("by card", alerts.byCard(all, cards)["c-latency"], list[2])
check("how many fire", alerts.count(all, "firing"), 2)

check("a link by id", alerts.link(list[2], "http://host/g/"), "http://host/g/alerting/grafana/r-latency/view")
check(
  "a link by name",
  alerts.link(list[1], "http://host"),
  "http://host/alerting/list?search=rule%3A%22Stuck%20queue%22"
)

local began, ended = alerts.changes({ [list[2].id] = list[2], gone = list[3] }, list)
check(
  "what began and what ended",
  { #began, began[1].name, #ended, ended[1].name },
  {
    1,
    "Stuck queue",
    1,
    "Memory",
  } :: { any }
)

local steps: { types.Step } = { { color = "green" }, { color = "orange", value = 135 }, { color = "red", value = 150 } }
local low: { types.Step } = { { color = "red" }, { color = "orange", value = 80 }, { color = "green", value = 90 } }
check("limits of a panel", limits.available(steps), { "critical", "warning" })
check("only one", limits.available({ steps[1], steps[2] }), { "warning" })
check("none", limits.available(nil), {})
check("bad when low", { limits.valueOf(low, "critical"), limits.valueOf(low, "warning") }, { 80, 80 })

local model: any =
  { thresholds = steps, unit = "ms", series = { { name = "a", last = 120 }, { name = "b", last = 144 } } }
local worst: any = limits.worst(model)
check("the worst value", { worst.name, worst.value, worst.unit }, { "b", 144, "ms" } :: { any })
check("past the warning, not the critical", { limits.isPast(worst, "warning"), limits.isPast(worst, "critical") }, {
  true,
  false,
})
check("nothing to read", limits.worst({ series = {} } :: any), nil)

testing.finish()
