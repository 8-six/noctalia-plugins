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

return table.freeze(M)
