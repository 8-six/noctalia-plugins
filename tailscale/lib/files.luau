--!strict
-- A folder to choose a file from, with the newest files first.

export type File = { name: string, path: string, isFolder: boolean, size: number, changedAt: number }

local MOST_ASKED = 400 -- asking about each file of a folder takes time that the host limits

local M = {}

function M.name(path: string): string
  return string.match(path, "([^/]+)/*$") or path
end

function M.parent(path: string): string
  local parent = string.match(path, "^(.+)/[^/]+/*$")

  return parent or "/"
end

function M.join(folder: string, name: string): string
  return if string.sub(folder, -1) == "/" then folder .. name else `{folder}/{name}`
end

-- The folder for downloads, from the text of `user-dirs.dirs`. nil when it does not say.
function M.downloads(settings: string, home: string): string?
  local folder = string.match(`\n{settings}`, '\nXDG_DOWNLOAD_DIR="([^"\n]+)"')

  if folder == nil then
    return nil
  end

  return (string.gsub(folder, "^%$HOME", (string.gsub(home, "%%", "%%%%"))))
end

local function isBefore(a: File, b: File): boolean
  if a.isFolder ~= b.isFolder then
    return a.isFolder
  elseif a.isFolder or a.changedAt == b.changedAt then
    return string.lower(a.name) < string.lower(b.name)
  end

  return a.changedAt > b.changedAt
end

-- Folders first, without the hidden ones. nil when the folder cannot be read. In a folder with very many of them, only
-- those whose names have the letters of the search are asked about.
function M.list(folder: string, letters: string): { File }?
  local names = noctalia.listDir(folder)

  if names == nil then
    return nil
  end

  local wanted = string.lower(letters)
  local found: { File } = {}
  table.sort(names)

  for _, name in names do
    if string.sub(name, 1, 1) ~= "." and string.find(string.lower(name), wanted, 1, true) then
      local path = M.join(folder, name)
      local info = noctalia.fileInfo(path)

      if info then
        table.insert(
          found,
          { name = name, path = path, isFolder = info.isDir, size = info.size, changedAt = info.mtime }
        )
      end

      if #found >= MOST_ASKED then
        break
      end
    end
  end

  table.sort(found, isBefore)

  return found
end

return table.freeze(M)
