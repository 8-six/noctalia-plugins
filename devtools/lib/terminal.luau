--!strict
-- A terminal whose programs go through the capture and trust its certificate. The system does not.

local commands = require("../shared/command.luau")

local PROXIES = { "http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY", "all_proxy" }
-- OpenSSL and Go, curl, Python's requests, and Node.
local AUTHORITIES = { "SSL_CERT_FILE", "CURL_CA_BUNDLE", "REQUESTS_CA_BUNDLE", "NODE_EXTRA_CA_CERTS" }

local M = {}

function M.command(port: number, authority: string): string
  local words = { "env", "no_proxy=", "NO_PROXY=" }

  for _, name in PROXIES do
    table.insert(words, `{name}=http://127.0.0.1:{port}`)
  end

  for _, name in AUTHORITIES do
    table.insert(words, `{name}={authority}/mitmproxy-ca-cert.pem`)
  end

  return `{commands.words(words)} "$\{SHELL:-sh}"`
end

return table.freeze(M)
