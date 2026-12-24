--!strict
-- The shell's design tokens, copied from lib/ui/style.h of Noctalia 5.8 under the same names. The shell
-- multiplies what a plugin draws by the UI scale, but gives scripts no way to read these, so this is
-- the only file with raw sizes: everything else is one of them, or is worked out from one.

return table.freeze({
  SPACE = table.freeze({ xs = 4, sm = 8, md = 12, lg = 16 }),
  CARD_PADDING = 14,
  PANEL_PADDING = 14,
  RADIUS = table.freeze({ sm = 3, md = 6, lg = 9, xl = 12 }), -- before the corner scale; a card has xl
  BORDER = 1,
  FOCUS_BORDER = 2,
  THICK_BORDER = 3,
  TYPE = table.freeze({ mini = 11, caption = 13, body = 14, title = 16, header = 20 }),
  GLYPH = 16,
  CONTROL = table.freeze({ sm = 32, md = 38, lg = 44 }), -- heights of `controlSize`
  SCROLL_GUTTER = 11,
  ANIMATION_MS = table.freeze({ fast = 100, normal = 200, slow = 400 }),
})
