--!strict
-- Grafana links, read and built.

local testing = require("../../.tools/testing.luau")

local urlparse = require("../lib/urlparse.luau")

local check = testing.check

local u: any = urlparse.parse(
  "http://grafana.example/d/MHu5KQ6Gk/monitoring?from=2026-11-17T17:14:31.313Z"
    .. "&to=2026-12-17T17:14:31.313Z&timezone=browser&var-region=$__all&var-site=$__all&refresh=1h&viewPanel=panel-49"
)
check("base", u.base, "http://grafana.example")
check("uid", u.uid, "MHu5KQ6Gk")
check("slug", u.slug, "monitoring")
check("panel", u.panelId, 49)
check("from", u.from, "2026-11-17T17:14:31.313Z")
check("refresh", u.refresh, "1h")
check("vars", u.vars.region, { "$__all" })
check("varOrder", u.varOrder, { "region", "site" })
local u2: any =
  urlparse.parse("https://h.example:3000/grafana/d/abc/x?orgId=2&viewPanel=7&var-a=1&var-a=2&from=now-6h&to=now#frag")
check("subpath", u2.base, "https://h.example:3000/grafana")
check("old viewPanel", u2.panelId, 7)
check("orgId", u2.orgId, 2)
check("multi var", u2.vars.a, { "1", "2" })
local u3: any = urlparse.parse("http://h/d-solo/xyz/s?panelId=3&var-q=a%20b%2Cc")
check("solo", u3.isSolo, true)
check("solo panel", u3.panelId, 3)
check("decode", u3.vars.q, { "a b,c" })
local u4: any = urlparse.parse("http://h/d/uidonly")
check("no slug", u4.slug, nil)
check("no panel", u4.panelId, nil)
local _, err = urlparse.parse("ftp://h/d/x")
check("bad scheme", err, "not_http")
local _, err2 = urlparse.parse("http://h/dashboard/db/old")
check("legacy", err2, "legacy_slug")
local _, err3 = urlparse.parse("http://h/explore")
check("not dash", err3, "not_dashboard")
check("normalizeBase", urlparse.normalizeBase("HTTP://Host:80/"), "http://host")
check(
  "build",
  urlparse.build({
    base = "http://h",
    uid = "u1",
    slug = "s",
    panelId = 4,
    from = "now-6h",
    to = "now",
    vars = { b = { "x" }, a = { "1", "2" } },
  }),
  "http://h/d/u1/s?from=now-6h&to=now&var-a=1&var-a=2&var-b=x&viewPanel=panel-4"
)

check("normalizeBase https port", urlparse.normalizeBase("https://h:443/grafana/"), "https://h/grafana")
check("normalizeBase keeps other ports", urlparse.normalizeBase("http://h:8080"), "http://h:8080")

testing.finish()
