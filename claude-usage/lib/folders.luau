--!strict
-- The folders of Claude Code, one per account, and what to call each.

-- `isDefault` is the one that Claude Code takes without CLAUDE_CONFIG_DIR, and keeps its file beside instead of inside.
export type Folder = { path: string, name: string?, isDefault: boolean }

local M = {}

local function trimmed(path: string): string
  return if #path > 1 then (string.gsub(path, "/+$", "")) else path
end

-- From the setting: `~/.claude-work`, or `Work = ~/.claude-work`.
function M.listed(lines: { string }, home: string): { Folder }
  local found: { Folder } = {}

  for _, line in lines do
    local name, path = string.match(line, "^%s*([^=/~][^=]-)%s*=%s*(.-)%s*$")
    local full =
      trimmed((string.gsub(path or string.match(line, "^%s*(.-)%s*$") or "", "^~", (string.gsub(home, "%%", "%%%%")))))

    if string.sub(full, 1, 1) == "/" then
      table.insert(found, { path = full, name = name, isDefault = full == `{home}/.claude` })
    end
  end

  return found
end

-- Whether a folder beside the default one may be of another account.
function M.isLike(name: string): boolean
  return string.find(name, "^%.?claude[%-_%.]%w") ~= nil
end

local function capital(word: string): string
  return string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)
end

-- The name that the setting gives, the end of `.claude-work`, or who has the login.
function M.label(folder: Folder, plan: string?, organization: string?, person: string?): string
  local suffix = string.match(folder.path, "%.?claude[%-_%.]([^/]+)$")
  local isShared = plan == "team" or plan == "enterprise"

  if folder.name then
    return folder.name
  elseif suffix then
    return capital(suffix)
  end

  return (if isShared then organization else person) or person or organization or "Claude"
end

-- Two letters: of two words, or the first two of one.
function M.letters(name: string): string
  local first, second = string.match(name, "^(%S)%S*%s+(%S)")

  return string.upper(
    if first and second
      then first .. second
      else string.sub(name, 1, utf8.offset(name, 3) and utf8.offset(name, 3) - 1 or #name)
  )
end

return table.freeze(M)
