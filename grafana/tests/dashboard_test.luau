--!strict
-- Dashboard JSON to panels and variables.

local testing = require("../../.tools/testing.luau")

local dashboard = require("../lib/dashboard.luau")

local check = testing.check

local d: any = {
  panels = {
    {
      id = 1,
      type = "timeseries",
      title = "TS",
      targets = {
        { refId = "A", expr = 'up{x=~"$dist"}' },
        { refId = "B", hide = true },
      },
      fieldConfig = {
        defaults = {
          unit = "percent",
          thresholds = { steps = { { color = "green" }, { value = 80, color = "red" } } },
        },
        overrides = {
          {
            matcher = { id = "byName", options = "a" },
            properties = { { id = "displayName", value = "Alpha" } },
          },
        },
      },
    },
    {
      id = 10,
      type = "row",
      collapsed = true,
      panels = { { id = 11, type = "stat", title = "S", options = { reduceOptions = { calcs = { "mean" } } } } },
    },
    { id = 12, type = "news", title = "N" },
  },
  templating = {
    list = {
      {
        name = "dist",
        type = "custom",
        query = "North,South : south",
        includeAll = true,
        multi = true,
        current = { value = { "$__all" } },
      },
      { name = "c", type = "constant", query = "k" },
    },
  },
}
check("lists the panels inside collapsed rows", #dashboard.panelList(d), 3)
local spec = dashboard.normalize(dashboard.findPanel(d, 1))
check("spec type", spec.type, "timeseries")
check("spec unit", spec.unit, "percent")
check("spec targets", #spec.targets, 1)
check("spec thresholds", (spec.thresholds :: any)[2].value, 80)
check("spec override", (spec.overrides.a :: any).displayName, "Alpha")
check("row child", dashboard.normalize(dashboard.findPanel(d, 11)).reduceCalc, "mean")
check("unsupported", dashboard.normalize(dashboard.findPanel(d, 12)).supported, false)
local vs = dashboard.variables(d, { c = { "z" } })
check("custom options", vs[1].options, { "North", "south" })
check("current all", vs[1].values, { "$__all" })
check("url override", vs[2].values, { "z" })
check("used vars", #dashboard.usedVariables(spec, vs), 1)
check("panel list", dashboard.panelList(d)[2].title, "S")

testing.finish()
