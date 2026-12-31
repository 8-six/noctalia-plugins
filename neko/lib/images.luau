--!strict
-- The browsers and desktops that neko runs, the most used first.

export type Image = { id: string, name: string, glyph: string, alias: string? }

local ALL: { Image } = {
  { id = "firefox", name = "Firefox", glyph = "brand-firefox" },
  { id = "google-chrome", name = "Chrome", glyph = "brand-chrome", alias = "chrome" },
  { id = "chromium", name = "Chromium", glyph = "world" },
  { id = "brave", name = "Brave", glyph = "shield" },
  { id = "microsoft-edge", name = "Edge", glyph = "brand-edge", alias = "edge" },
  { id = "vivaldi", name = "Vivaldi", glyph = "brand-vivaldi" },
  { id = "opera", name = "Opera", glyph = "brand-opera" },
  { id = "tor-browser", name = "Tor", glyph = "shield-lock" },
  { id = "ungoogled-chromium", name = "Ungoogled", glyph = "world" },
  { id = "waterfox", name = "Waterfox", glyph = "droplet" },
  { id = "xfce", name = "Xfce", glyph = "mouse" },
  { id = "kde", name = "KDE", glyph = "device-desktop" },
  { id = "remmina", name = "Remmina", glyph = "server" },
  { id = "vlc", name = "VLC", glyph = "cone" },
}

local SHOWN = 8 -- in the panel, besides the page with all of them

local M = { ALL = ALL, DEFAULT = "firefox" }

-- By its name or by the short one that neko.conf also takes.
function M.find(id: string?): Image?
  for _, image in ALL do
    if id and (image.id == id or image.alias == id) then
      return image
    end
  end

  return nil
end

-- The ones to choose from first: those with these names, or the most used without any. `chosen` is always there.
function M.first(names: { string }, chosen: string): { Image }
  local found: { Image } = {}

  for _, name in names do
    local image = M.find(name)

    if image and not table.find(found, image) then
      table.insert(found, image)
    end
  end

  if #found == 0 then
    found = table.move(ALL, 1, SHOWN, 1, {} :: { Image })
  end

  local image = M.find(chosen)

  if image and not table.find(found, image) then
    found[math.min(#found + 1, math.max(#found, SHOWN))] = image
  end

  return found
end

return table.freeze(M)
