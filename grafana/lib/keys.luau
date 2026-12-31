--!strict
-- Keys in noctalia.state. The service writes "service.*" and "card.<id>"; every other entry writes
-- only its own "cmd.*" key.

return table.freeze({
  PANEL_ID = "8-six/grafana:dashboard",
  COMPACT_ID = "8-six/grafana:compact",
  EXPANDED_ID = "8-six/grafana:expanded",

  STATUS = "service.status",
  CONFIG = "service.config",
  CARD_PREFIX = "card.",
  ALERTS = "service.alerts",
  LOADING = "service.loading", -- { [card id] = true }
  ACK_PREFIX = "service.ack.",

  CMD_PREFIX = "cmd.",
  CMD_SOURCES = table.freeze({ "panel", "expanded", "compact", "launcher" }),
  HEARTBEAT = "cmd.heartbeat", -- { id, cards, open?, refresh?, t }

  PREVIEW = "service.preview", -- { token, state }: unsaved changes, drawn
  FOCUS = "panel.focus", -- { id?, edit?, detail?, alert?, t }: the card, or the alert ("" for the list)
})
