--!strict
-- The page of the HTTP client: the saved requests at the left, the one being edited and its answer at the right.

local answer = require("./answer.luau")
local collection = require("./collection.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local picker = require("./picker.luau")
local picks = require("./picks.luau")
local requests = require("../lib/requests.luau")
local snippets = require("../lib/snippets.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

export type Actions = {
  send: (times: number, together: number) -> (),
  trim: () -> (),
  drop: (units: { string }) -> (), -- from the draft
  save: () -> (),
  open: (request: requests.Request) -> (), -- in the editor
  remove: (id: string) -> (),
  importClipboard: () -> (),
  importFile: (path: string) -> (),
  keep: () -> (), -- writes the book down
  filled: () -> requests.Request, -- the draft with its variables
}

local LIST, METHOD = 172, 100
local BETWEEN = 18
local ICONS = 4 -- after the pickers
local TIMES, TOGETHER = { 10, 20, 50, 100 }, { 1, 4, 10 }

local M = {}

local function methodOf(view: views.View): picker.Pick
  local draft = view.state.book.draft

  return {
    key = "method",
    width = style.text(METHOD),
    names = requests.METHODS :: any,
    ids = requests.METHODS :: any,
    chosen = draft.method,
    onPick = function(id)
      view.update(function()
        draft.method = id
      end)
    end,
  }
end

local function url(view: views.View, actions: Actions): UiNode
  local draft = view.state.book.draft
  local sending = view.session.sending.state ~= "idle"

  local function send()
    if draft.url == "" then
      return
    elseif requests.isSafe(draft) or draft.method == "POST" or view.state.confirming == "send" then
      actions.send(1, 1)
    else
      view.update(function(state)
        state.confirming = "send"
      end)
    end
  end

  return kit.row("url", {
    picker.draw(view, methodOf(view)),
    ui.input({
      key = `address{view.state.revision}`,
      value = draft.url,
      placeholder = "https://example.com/{{path}}",
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(typed)
        draft.url = typed
      end,
      onSubmit = send,
    }),
    if sending
      then kit.button({
        key = "abort",
        text = noctalia.tr("cancel"),
        onClick = function()
          view.send("abort")
        end,
      })
      else kit.button({
        key = "send",
        text = noctalia.tr(if view.state.confirming == "send" then "client.sure" else "client.send"),
        variant = if view.state.confirming == "send" then "destructive" else "primary",
        onClick = send,
      }),
  })
end

local function toggle(view: views.View, field: "isMeasuring" | "isCopying" | "isNaming"): () -> ()
  return function()
    view.update(function(state: any)
      local isOn = state[field]
      state.isMeasuring, state.isCopying, state.isNaming, state.confirming = false, false, false, nil
      state[field] = not isOn
    end)
  end
end

local function numbers(key: string, list: { number }, chosen: number, ending: string, onChoose: (number) -> ()): UiNode
  local names: { kit.View } = {}

  for i, number in list do
    names[i] = { id = tostring(number), words = `{number}{ending}` }
  end

  return kit.views(key, names, tostring(chosen), function(id)
    onChoose(tonumber(id) or chosen)
  end)
end

local function measureRow(view: views.View, actions: Actions): UiNode
  local state = view.state
  local children: { UiNode } = {
    numbers("times", TIMES, state.times, "×", function(times)
      view.update(function()
        state.times = times
      end)
    end),
    label.quiet(noctalia.tr("client.together"), { key = "together" }),
    numbers("together_count", TOGETHER, state.together, "", function(together)
      view.update(function()
        state.together = together
      end)
    end),
  }

  local isSafe = requests.isSafe(state.book.draft)
  table.insert(children, kit.space())
  table.insert(
    children,
    kit.button({
      key = "measure",
      text = noctalia.tr(if state.confirming == "measure" then "client.sure" else "client.measure"),
      variant = if state.confirming == "measure" then "destructive" else "primary",
      isEnabled = view.session.sending.state == "idle",
      onClick = function()
        if isSafe or state.confirming == "measure" then
          actions.send(state.times, state.together)
        else
          view.update(function()
            state.confirming = "measure"
          end)
        end
      end,
    })
  )

  return kit.row("measuring", children)
end

local function copyRow(view: views.View, actions: Actions): UiNode
  local children: { UiNode } = { label.quiet(noctalia.tr("client.copy_as"), { key = "words" }) }

  for _, language in snippets.LANGUAGES do
    table.insert(
      children,
      kit.button({
        key = language,
        text = noctalia.tr(`copy.{language}`),
        onClick = function()
          noctalia.copyToClipboard(snippets.of(language, actions.filled()), "text/plain")
          view.update(function(state)
            state.isCopying = false
          end)
        end,
      })
    )
  end

  return kit.row("copying", children)
end

local function namingRow(view: views.View, actions: Actions): UiNode
  local draft: any = view.state.book.draft

  local function field(key: "folder" | "name"): UiNode
    return ui.input({
      key = `{key}{view.state.revision}`,
      value = draft[key],
      placeholder = noctalia.tr(`client.{key}`),
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(typed)
        draft[key] = typed
      end,
      onSubmit = function()
        actions.save()
      end,
    })
  end

  return kit.row("naming", {
    field("folder"),
    field("name"),
    kit.button({ key = "save", text = noctalia.tr("client.save"), variant = "primary", onClick = actions.save }),
  })
end

-- What the request goes out with, and what else can be done with it.
local function options(view: views.View, width: number, actions: Actions): (UiNode, UiNode?, number)
  local state = view.state
  local children, choices, height =
    picks.draw(view, state.book.draft, width - ICONS * (style.CONTROL.sm + style.GAP.mark), true)

  local rest = {
    kit.space(),
    kit.icon(
      "trim",
      "filter",
      noctalia.tr("client.trim"),
      actions.trim,
      requests.isSafe(state.book.draft) and view.session.sending.state == "idle"
    ),
    kit.toggle("repeat", "repeat", noctalia.tr("client.repeat"), state.isMeasuring, toggle(view, "isMeasuring")),
    kit.toggle("copy", "copy", noctalia.tr("client.copy"), state.isCopying, toggle(view, "isCopying")),
    kit.toggle("save", "device-floppy", noctalia.tr("client.save"), state.isNaming, toggle(view, "isNaming")),
  }

  return ui.row(
    { key = "options", gap = style.GAP.mark, align = "center" },
    table.move(rest, 1, #rest, #children + 1, children)
  ),
    choices,
    height
end

-- The row that one of the icons opened.
local function more(view: views.View, actions: Actions): UiNode?
  if view.state.isMeasuring then
    return measureRow(view, actions)
  elseif view.state.isCopying then
    return copyRow(view, actions)
  end

  return if view.state.isNaming then namingRow(view, actions) else nil
end

local function editor(view: views.View, width: number, height: number, actions: Actions): UiNode
  local state = view.state
  local line, choices, open = options(view, width, actions)
  local children = { url(view, actions) }
  local rowsTaken = 2
  local taken = 0

  if state.choosing == "method" then
    table.insert(children, picker.choices(view, methodOf(view)) :: any)
    taken = picker.height(methodOf(view)) + 2 * style.SPACE.xs + style.SPACE.sm
  end

  table.insert(children, line)

  if choices then
    table.insert(children, choices)
    taken = open + style.SPACE.sm
  end

  local opened = more(view, actions)

  if opened then
    table.insert(children, opened)
    rowsTaken += 1
  end

  if state.note then
    table.insert(children, label.quiet(state.note, { key = "note", maxWidth = width, maxLines = 2 }))
    rowsTaken += 1
  end

  local rest = height - taken - rowsTaken * (style.CONTROL.sm + style.SPACE.sm)
  table.insert(children, answer.draw(view, width, rest, actions.drop))

  return ui.column({ key = "editor", width = width, gap = style.SPACE.sm, align = "stretch" }, children)
end

function M.draw(view: views.View, actions: Actions): { views.Part }
  local width = view.width - LIST - BETWEEN

  return {
    {
      key = "client",
      children = {
        ui.row({ key = "columns", gap = BETWEEN, align = "start" }, {
          collection.draw(view, LIST, view.height, actions),
          editor(view, width, view.height, actions),
        }),
      },
    },
  }
end

return table.freeze(M)
