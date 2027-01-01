--!strict
-- Shared record types. Requiring this module only brings the types in.

local bento = require("../shared/bento.luau")

export type Step = { value: number?, color: string }

export type Var = {
  name: string,
  type: string?,
  values: { string }, -- selected values; "$__all" means All
  options: { string }?, -- every known value, used to expand All
  allValue: string?,
  multi: boolean?,
  includeAll: boolean?,
  label: string?,
  hide: number?,
}

export type VarMap = { [string]: Var? }

export type FieldOverride = {
  displayName: string?,
  color: string?,
  unit: string?,
  decimals: number?,
  thresholds: { Step }?,
  isColored: boolean?, -- table cells take the threshold color
  hidden: boolean?,
}

export type Transform = { id: string, options: Json }

export type ChartKind = "timeseries" | "barchart" | "stat" | "gauge" | "bargauge" | "piechart" | "table" | "text"

-- A Grafana panel reduced to what a card uses.
export type Spec = {
  panelId: number,
  type: ChartKind,
  rawType: string,
  supported: boolean,
  title: string,
  description: string?,
  datasource: Json,
  targets: { Json },
  unit: string?,
  decimals: number?,
  min: number?,
  max: number?,
  thresholds: { Step }?,
  reduceCalc: string?,
  interval: string?,
  maxDataPoints: number?,
  timeFrom: string?,
  timeShift: string?,
  transforms: { Transform }?, -- the ones a card can redo
  transformations: number, -- how many it cannot
  isStacked: boolean?,
  xField: string?, -- the categories of a column chart
  areRows: boolean?, -- one item per row, not per column
  isColored: boolean?,
  libraryPanelUid: string?,
  content: string?,
  overrides: { [string]: FieldOverride? },
}

export type Range = { from: string?, to: string? }

export type Upstream = {
  shape: number?, -- how the panel was read; an older card is read again
  spec: Spec,
  vars: { Var },
  refresh: string?,
  time: Range?,
}

export type Snapshot = { upstream: Upstream?, version: number?, reason: string? }

export type Notice = {
  kind: "updated" | "pending" | "not_reproducible" | "dashboard_gone" | "undone",
  at: number,
  reason: string?,
  version: number?,
  changes: { string }?,
}

export type Source = {
  kind: "import" | "query",
  upstream: Upstream,
  url: string?,
  base: string?,
  uid: string?,
  slug: string?,
  panelId: number?,
  dashboardTitle: string?,
  folder: string?,
  version: number?,
  ignoredVersion: number?,
  urlVars: { [string]: { string }? }?,
  previous: Snapshot?,
  pending: Snapshot?,
  notice: Notice?,
  checkedAt: number?,
  importedAt: number?,
}

export type Limit = "warning" | "critical"

export type CardSize = { compact: number?, wide: number? }

export type Card = {
  id: string,
  connection: string,
  source: Source,
  sync: ("auto" | "warn" | "off")?,
  overrides: { [string]: any }?,
  vars: { [string]: { string }? }?,
  range: Range?,
  refresh: string?,
  span: number?,
  height: ("sm" | "md" | "lg")?,
  size: CardSize?, -- widths set by dragging, in twelfths of a row
  bodyHeight: number?, -- set by dragging, in pixels; wins over `height`
  look: { [string]: any }?, -- how its chart looks, where it differs from the settings
  colors: ("theme" | "grafana")?,
  aliases: { string }?,
  warn: Limit?, -- tells when a value passes this limit, also with the panel closed
}

export type SecretStore = "keyring" | "file" | "external"

export type Connection = {
  id: string,
  name: string,
  url: string,
  auth: "basic" | "token" | "none",
  username: string?,
  secretStore: SecretStore?,
  secretFile: string?,
  insecureTls: boolean?,
  orgId: number?,
  authStopped: string?, -- published only
  usedBy: number?, -- published only
}

export type Layout = {
  columns: number,
  wideColumns: number?,
  order: { string },
  places: bento.Places?, -- once the user arranged the cards freely
  widePlaces: bento.Places?,
  bar: { string }?, -- the cards of the bar widgets that name none
}

export type Config = {
  version: number,
  connections: { Connection },
  cards: { Card },
  layout: Layout,
}

-- What the service publishes for the other entries.
export type PublishedConfig = {
  connections: { Connection },
  cards: { Card },
  layout: Layout,
  isReadOnly: boolean,
  warning: string?,
  defaultBackend: SecretStore,
  rev: number,
  startedAt: number, -- when the service did
}

export type AlertState = "firing" | "pending"

-- A rule of Grafana that is not normal.
export type Alert = {
  id: string,
  connection: string,
  uid: string?,
  name: string,
  state: AlertState,
  isMild: boolean, -- a warning, by its labels
  count: number, -- of instances
  subject: string?, -- what the first instance is about
  since: number?, -- in ms
  summary: string?,
  place: string, -- folder and group
  labels: { string }, -- "name=value"
  dashboardUid: string?,
  panelId: number?,
}

export type Alerts = {
  list: { Alert },
  normal: number,
  problems: { [string]: string }, -- connection id to the error of its last reading
}

export type Status = { cards: number, errors: number, busy: number, isOffline: boolean, warning: string? }

-- A gap-free run of samples. `at` is the zero-based column of its first value.
export type Segment = { at: number, values: { number } }

export type SeriesModel = {
  name: string,
  color: string?, -- Grafana color name or hex, only when the panel sets one
  unit: string?,
  segments: { Segment },
  first: number?,
  last: number?,
  min: number?,
  max: number?,
  reduced: number?,
}

export type ItemModel = {
  name: string,
  value: number?,
  color: string?,
  segments: { Segment }?,
  first: number?,
  lo: number?,
  hi: number?,
}

export type TableModel = {
  columns: { string },
  numeric: { boolean },
  rows: { { string } },
  colors: { { string } }?, -- colors[row][column], "" for none
  ranks: { { number } }?, -- ranks[column][row], the place of the row in ascending order
  total: number,
}

export type ColumnGroup = { name: string, color: string?, unit: string?, values: { number }, total: number }
export type ColumnsModel = { names: { string }, groups: { ColumnGroup }, isStacked: boolean }

export type Model = {
  version: number,
  kind: ChartKind,
  unit: string?,
  decimals: number?,
  thresholds: { Step }?,
  colors: string,
  fromMs: number,
  toMs: number,
  buckets: number,
  yMin: number?,
  yMax: number?,
  yFixedMin: boolean?,
  yFixedMax: boolean?,
  series: { SeriesModel }?,
  items: { ItemModel }?,
  table: TableModel?,
  columns: ColumnsModel?,
  content: string?,
  hiddenSeries: number?,
  errors: { string },
  notices: { string },
}

export type CardStatus = "idle" | "ok" | "error"

export type CardState = {
  status: CardStatus,
  isLoading: boolean,
  errorKind: string?,
  error: string?,
  errorVar: string?,
  varOptions: { [string]: { string }? }?,
  fetchedAt: number?,
  nextAt: number?,
  isStale: boolean,
  model: Model?,
}

export type Reply = {
  ok: boolean,
  error: string?,
  message: string?,
  status: number?,
  [string]: any,
}

export type ReplyFn = (Reply) -> ()

type Json = any

return table.freeze({})
