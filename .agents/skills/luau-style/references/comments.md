# Comments

A reader trusts comments that are always true, and one stale line teaches them to skip the rest.

A comment says what the code cannot: **why** it is done this way, a unit, an invariant, a limit of the host.

- **Above** the line or function it explains: full sentences in the present tense, ending with a period.
- **Trailing** only beside a value or a field: `local FIT_BODY = 112 -- the least a row shrinks to on its own`.
- A function gets one when its name and types leave a question: what `nil` means, who may change the table it returns,
  when it is called.
- A way around the host names the behavior: `-- A row ignores the width of a label, so the box carries it.`
- A comment that marks a section inside a function means the function wants splitting.

Delete a comment that repeats the name or the next line, tells what the code used to be, or holds code. History
belongs in the commit message. When you change code, reread the comments above it.

A suppression (`-- selene: allow(...)`, `--!nocheck`, `--!nonstrict`) and a `TODO` carry their reason on the same line
or the one above. Remove a suppression that no longer suppresses anything.
