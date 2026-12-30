--!strict
-- The parts that the cards of the disks share.

local format = require("../lib/format.luau")
local label = require("../shared/label.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")

local MOUNTS, MOUNTS_LEAST = 4, 3 -- lines of the card at the side; with fewer disks, its graph has the rest
local ARROW = 12
local LINE_HEIGHT = 20
local PATH, SIZE, SIZE_LEAST = 92, 130, 320 -- the last is of the line
local NUMBER = 54 -- room for one beside the model, on average
local BLOCK_PITCH, BLOCK_HEIGHT = 8, 10

local FILESYSTEM_LEAST = 340 -- width with room for it beside the model
local WORDS_LEAST = 200

local M = {}

function M.lineHeight(): number
  return style.text(LINE_HEIGHT)
end

function M.line(mount: sample.Mount, width: number): UiNode
  local path, size = style.text(PATH), style.text(SIZE)
  local hasSize = width >= SIZE_LEAST
  local room = width - path - style.GAP.block - (if hasSize then size + style.GAP.block else 0)
  local use = memory.share(mount.usedBytes, mount.totalBytes)

  return ui.row({ key = mount.path, height = M.lineHeight(), gap = style.GAP.block, align = "center" }, {
    label.cell(path, "start", label.value(mount.path, { fontSize = style.TYPE.dense })),
    meter.level(
      room // BLOCK_PITCH,
      room,
      BLOCK_HEIGHT,
      { { share = use, color = meter.color(use, style.color("disks")) } }
    ),
    if hasSize
      then label.cell(size, "end", label.quiet(`{format.bytes(mount.usedBytes)} / {format.bytes(mount.totalBytes)}`))
      else ui.spacer({}),
  })
end

-- The main disk: what it is at the start, and how it is at the end.
function M.about(disks: sample.Disks, width: number): UiNode
  local main = disks.mounts[1]
  local numbers = { label.quiet(noctalia.tr("active", { share = format.percent(disks.activity) })) }

  if width >= FILESYSTEM_LEAST then
    table.insert(numbers, 1, label.quiet(main.filesystem))
  end

  if disks.celsius then
    table.insert(numbers, label.quiet(format.degrees(disks.celsius)))
  end

  local room = width - #numbers * (style.text(NUMBER) + style.SPACE.md)
  local children = {
    label.cell(room, "start", label.quiet(disks.model or "")),
    ui.spacer({ flexGrow = 1 }),
  }
  table.move(numbers, 1, #numbers, #children + 1, children)

  return ui.row({ key = "about", height = M.lineHeight(), gap = style.SPACE.md, align = "center" }, children)
end

-- With one letter for each in a narrow card.
function M.rates(disks: sample.Disks, width: number): { UiNode }
  local isNarrow = width < WORDS_LEAST

  return {
    label.quiet(noctalia.tr(if isNarrow then "reading_short" else "reading", { rate = format.rate(disks.read) })),
    label.quiet(noctalia.tr(if isNarrow then "writing_short" else "writing", { rate = format.rate(disks.written) })),
  }
end

local function arrow(glyph: string, bytes: number, role: style.Role): UiNode
  return ui.row({ key = glyph, gap = style.GAP.mark, align = "center" }, {
    ui.glyph({ name = glyph, size = ARROW, color = style.color(role) }),
    label.value(format.rate(bytes), { fontSize = style.TYPE.dense }),
  })
end

-- What it reads and writes, in the colors and directions of the graph.
function M.arrows(disks: sample.Disks, width: number): UiNode
  return ui.row(
    { key = "arrows", width = width, height = M.lineHeight(), align = "center", justify = "space_between" },
    {
      arrow("arrow-up", disks.read, "received"),
      arrow("arrow-down", disks.written, "sent"),
    }
  )
end

function M.free(mount: sample.Mount): string
  return noctalia.tr("free", { size = format.bytes(mount.totalBytes - mount.usedBytes) })
end

-- The first disk, besides the main one, that is almost full.
function M.warning(disks: sample.Disks, width: number): UiNode?
  for index = 2, #disks.mounts do
    local mount = disks.mounts[index]
    local use = memory.share(mount.usedBytes, mount.totalBytes)

    if meter.color(use, "") == "error" then
      return label.quiet(`{format.percent(use)} {mount.path}`, { color = "error", maxWidth = width })
    end
  end

  return nil
end

-- The height of the lines that `mounts` leave empty.
function M.spareHeight(mounts: { sample.Mount }): number
  return (MOUNTS - math.clamp(#mounts, MOUNTS_LEAST, MOUNTS)) * (style.text(LINE_HEIGHT) + style.SPACE.sm)
end

-- A card with every disk but the main one.
function M.others(disks: sample.Disks, width: number): UiNode
  local lines: { UiNode } = {}

  for index = 2, #disks.mounts do
    lines[index - 1] = M.line(disks.mounts[index], layout.inside(width))
  end

  return style.card({ key = "others", width = width, gap = style.SPACE.sm }, lines)
end

return table.freeze(M)
