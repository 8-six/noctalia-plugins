--!strict
-- Sizes the shell has no name for in a prop, copied from lib/ui/style.h of Noctalia 5.8. Use one only
-- where a control of the shell, a prop left out or a named token cannot do it: colors, font weights,
-- button variants and control heights have names, and plain text, icons and borders have defaults.

return table.freeze({
  SPACE = table.freeze({ xs = 4, sm = 8, md = 12, lg = 16 }),
  CARD_PADDING = 14,
  CARD_GAP = 10, -- of the Monitor plugin, denser than the shell
  PANEL_PADDING = 14,
  RADIUS = table.freeze({ sm = 3, md = 6, lg = 9, xl = 12 }), -- before the corner scale; a card has xl
  LINE = 1, -- for a line drawn as a box; a border left out has the shell's own width
  FOCUS_BORDER = 2,
  THICK_BORDER = 3,
  TYPE = table.freeze({ mini = 11, dense = 12, caption = 13, body = 14, title = 16, header = 20 }), -- text left out is body
  CONTROL = table.freeze({ sm = 32, md = 38, lg = 44 }), -- to line things up with a control of that `controlSize`
  SCROLL_GUTTER = 11, -- what ui.scroll takes from its content to show the bar
  SCROLL_INSET = table.freeze({ x = 4, y = 8 }), -- its margin on each side, which no prop changes
  CARD_OPACITY = table.freeze({ solid = 1, soft = 0.88, glass = 0.65 }), -- by shell.panel.transparency_mode
  ANIMATION_MS = table.freeze({ fast = 100, normal = 200, slow = 400 }),
})
