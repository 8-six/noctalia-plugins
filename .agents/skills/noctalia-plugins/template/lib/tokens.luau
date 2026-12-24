--!strict
-- The shell's sizes, copied from lib/ui/style.h of Noctalia under the same names, since a plugin cannot
-- read them. The skill's references/tokens.md says how to use and extend this.

return table.freeze({
  SPACE = table.freeze({ xs = 4, sm = 8, md = 12, lg = 16 }),
  TYPE = table.freeze({ mini = 11, caption = 13, body = 14, title = 16, header = 20 }),
})
