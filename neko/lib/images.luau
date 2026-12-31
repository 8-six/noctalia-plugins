--!strict
-- The browsers and desktops that Neko has an image of, the most used first, and what is in each image.

export type Image = {
  id: string,
  name: string,
  glyph: string,
  alias: string?,
  hasNvidia: boolean?, -- a version that draws with the GPU
  isAmd64Only: boolean?,
  -- Where the browser keeps its logins, and the policy that clears them. Without them there is nothing to save.
  profile: string?,
  nvidiaProfile: string?, -- when that version has another place
  policy: string?,
}

local CHROMIUM_PROFILE = "/home/neko/.config/chromium"
local CHROMIUM_POLICY = "/etc/chromium/policies/managed/policies.json"
local REGISTRY, FOLDER, TAG = "ghcr.io", "m1k1o/neko", "3"
local AMD64 = "x86_64"

local ALL: { Image } = {
  {
    id = "firefox",
    name = "Firefox",
    glyph = "brand-firefox",
    hasNvidia = true,
    profile = "/home/neko/.mozilla/firefox/profile.default",
    policy = "/usr/lib/firefox/distribution/policies.json",
  },
  {
    id = "google-chrome",
    name = "Chrome",
    glyph = "brand-chrome",
    alias = "chrome",
    hasNvidia = true,
    profile = "/home/neko/.config/google-chrome",
    nvidiaProfile = CHROMIUM_PROFILE,
    policy = "/etc/opt/chrome/policies/managed/policies.json",
  },
  {
    id = "chromium",
    name = "Chromium",
    glyph = "world",
    hasNvidia = true,
    profile = CHROMIUM_PROFILE,
    policy = CHROMIUM_POLICY,
  },
  {
    id = "brave",
    name = "Brave",
    glyph = "shield",
    hasNvidia = true,
    profile = "/home/neko/.config/brave",
    policy = "/etc/brave/policies/managed/policies.json",
  },
  {
    id = "microsoft-edge",
    name = "Edge",
    glyph = "brand-edge",
    alias = "edge",
    hasNvidia = true,
    isAmd64Only = true,
    profile = "/home/neko/.config/microsoft-edge",
    policy = "/etc/opt/edge/policies/managed/policies.json",
  },
  {
    id = "vivaldi",
    name = "Vivaldi",
    glyph = "brand-vivaldi",
    profile = "/home/neko/.config/vivaldi",
    policy = "/etc/opt/vivaldi/policies/managed/policies.json",
  },
  { id = "opera", name = "Opera", glyph = "brand-opera", isAmd64Only = true },
  { id = "tor-browser", name = "Tor", glyph = "shield-lock", isAmd64Only = true },
  {
    id = "ungoogled-chromium",
    name = "Ungoogled",
    glyph = "world",
    isAmd64Only = true,
    profile = CHROMIUM_PROFILE,
    policy = CHROMIUM_POLICY,
  },
  {
    id = "waterfox",
    name = "Waterfox",
    glyph = "droplet",
    isAmd64Only = true,
    profile = "/home/neko/.waterfox/profile.default",
    policy = "/usr/lib/waterfox/distribution/policies.json",
  },
  { id = "xfce", name = "Xfce", glyph = "mouse" },
  { id = "kde", name = "KDE", glyph = "device-desktop" },
  { id = "remmina", name = "Remmina", glyph = "server" },
  { id = "vlc", name = "VLC", glyph = "cone" },
}

local SHOWN = 8 -- in the panel, besides the page with all of them

local M = { ALL = ALL, DEFAULT = "firefox", REGISTRY = REGISTRY, TAG = TAG }

local function literal(words: string): string
  return (string.gsub(words, "%p", "%%%0"))
end

-- By its name or by the short one that the settings also take.
function M.find(id: string?): Image?
  for _, image in ALL do
    if id and (image.id == id or image.alias == id) then
      return image
    end
  end

  return nil
end

-- `machine` is what `uname -m` says.
function M.runsOn(image: Image, machine: string): boolean
  return not image.isAmd64Only or machine == AMD64
end

function M.canUseNvidia(image: Image, machine: string): boolean
  return image.hasNvidia == true and machine == AMD64
end

-- Within the registry.
function M.repository(image: Image, usesNvidia: boolean): string
  return `{FOLDER}/{if usesNvidia then "nvidia-" else ""}{image.id}`
end

function M.reference(image: Image, usesNvidia: boolean): string
  return `{REGISTRY}/{M.repository(image, usesNvidia)}:{TAG}`
end

-- The image that a name stands for, and whether it is the one for NVIDIA. nil for other names and versions.
function M.ofReference(reference: string): (Image?, boolean)
  local name = string.match(reference, `^{literal(`{REGISTRY}/{FOLDER}/`)}([%w%-]+):{TAG}$`)

  if name == nil then
    return nil, false
  end

  local plain = string.match(name, "^nvidia%-(.+)$")

  return M.find(plain or name), plain ~= nil
end

function M.profile(image: Image, usesNvidia: boolean): string?
  return if usesNvidia and image.nvidiaProfile then image.nvidiaProfile else image.profile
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
