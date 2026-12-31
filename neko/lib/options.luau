--!strict
-- The settings that decide how a room runs.

export type Options = {
  engine: string, -- "auto", "podman" or "docker"
  gpu: string, -- "auto", "nvidia" or "off"
  tailscale: string, -- "auto", "on" or "off"
  savesLogins: boolean,
  guestsControl: boolean,
  adminPassword: string, -- empty for the one that the plugin made
  guestPassword: string,
  httpPort: number,
  httpsPort: number,
  webrtcPort: number,
  environment: { [string]: string },
}

-- Another setting decides these. Neko still reads the names of its version 2, which win over its file.
local MANAGED: { [string]: boolean? } = {
  NEKO_CONFIG = true,
  NEKO_PASSWORD = true,
  NEKO_PASSWORD_ADMIN = true,
  NEKO_LOCKS = true,
  NEKO_SESSION_LOCKED_CONTROLS = true,
  NEKO_BIND = true,
  NEKO_SERVER_BIND = true,
  NEKO_EPR = true,
  NEKO_TCPMUX = true,
  NEKO_UDPMUX = true,
  NEKO_WEBRTC_EPR = true,
  NEKO_WEBRTC_TCPMUX = true,
  NEKO_WEBRTC_UDPMUX = true,
  NEKO_NAT1TO1 = true,
  NEKO_WEBRTC_NAT1TO1 = true,
}
local MEMBERS = "^NEKO_MEMBER_" -- would replace the passwords
local NAME = "^[%a_][%w_]*$"

local M = {}

-- `get` is `noctalia.getConfig`.
function M.read(get: (key: string) -> any): Options
  local function words(key: string, default: string): string
    local value = get(key)

    return if type(value) == "string" and value ~= "" then value else default
  end

  local environment: { [string]: string } = {}
  local given = get("environment")

  for name, value in if type(given) == "table" then given else {} do
    environment[tostring(name)] = tostring(value)
  end

  return {
    engine = words("engine", "auto"),
    gpu = words("gpu", "auto"),
    tailscale = words("tailscale", "auto"),
    savesLogins = get("save_logins") == true,
    guestsControl = get("guest_control") == true,
    adminPassword = words("admin_password", ""),
    guestPassword = words("guest_password", ""),
    httpPort = tonumber(get("http_port")) or 8080,
    httpsPort = tonumber(get("https_port")) or 8443,
    webrtcPort = tonumber(get("webrtc_port")) or 59000,
    environment = environment,
  }
end

-- The variable that cannot be set, if there is one.
function M.badVariable(options: Options): string?
  for name in options.environment do
    if not string.find(name, NAME) or MANAGED[name] or string.find(name, MEMBERS) then
      return name
    end
  end

  return nil
end

-- Neko looks at the password to know who is an admin.
function M.hasSamePasswords(options: Options): boolean
  return options.adminPassword == options.guestPassword
end

function M.setsVideo(options: Options): boolean
  for name in options.environment do
    if string.find(name, "^NEKO_CAPTURE_VIDEO_") then
      return true
    end
  end

  return false
end

return table.freeze(M)
