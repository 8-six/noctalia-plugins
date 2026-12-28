--!strict
-- The shell's sizes, copied from lib/ui/style.h of Noctalia 5.8 under the same names, since a plugin
-- cannot read them.

return table.freeze({
  SPACE = table.freeze({ xs = 4, sm = 8, md = 12, lg = 16 }),
  PANEL_PADDING = 14,
  RADIUS = table.freeze({ md = 6, xl = 12 }), -- before the corner scale; a card has xl
  TYPE = table.freeze({ mini = 11, caption = 13, title = 16, header = 20 }),
  CONTROL = table.freeze({ sm = 32, md = 38 }),
  SCROLL_GUTTER = 11, -- what ui.scroll takes from its content to show the bar
  SCROLL_INSET = 4, -- its margin at the sides, which no prop changes
  SCROLL_INSET_TOP = 8, -- and above and below
  CARD_OPACITY = table.freeze({ solid = 1, soft = 0.88, glass = 0.65 }), -- by shell.panel.transparency_mode
  ANIMATION_MS = table.freeze({ fast = 100, normal = 200, slow = 400 }),
})
