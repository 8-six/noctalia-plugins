--!strict

local engines = require("../lib/engines.luau")
local ports = require("../lib/ports.luau")
local tailnet = require("../lib/tailnet.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

check("Podman is tried first", engines.wanted("auto"), { "podman", "docker" })
check("a choice stands alone", engines.wanted("docker"), { "docker" })
check("Podman of the user is ready", engines.problem("podman", 0, "true\n", ""), nil)
check("Podman of root is not", engines.problem("podman", 0, "false\n", ""), "podman_root")
check("Docker is ready", engines.problem("docker", 0, "29.1.3\n", ""), nil)

local DENIED = "permission denied while trying to connect to the docker API at unix:///run/user/1/docker.sock"
check("Docker is not for this user", engines.problem("docker", 1, "", DENIED), "docker_access")
check("its socket is known", engines.socket(DENIED), "/run/user/1/docker.sock")
check("or the usual one", engines.socket("permission denied"), "/var/run/docker.sock")
check(
  "Docker does not run",
  engines.problem("docker", 1, "", "Cannot connect to the Docker daemon at unix:///var/run/docker.sock."),
  "docker_off"
)
check("a port of Podman", engines.cause("rootlessport listen tcp 127.0.0.1:8080: bind: address already in use"), "port")
check("a port of Docker", engines.cause("Bind for 127.0.0.1:8080 failed: port is already allocated"), "port")
check("anything else is the start", engines.cause("no such device"), "start")
check("a digest is found", engines.hasDigest({ "a/b@sha256:01", "a/b@sha256:02" }, "02"), true)
check("a new one is not", engines.hasDigest({ "a/b@sha256:01" }, "03"), false)

local TCP = [[
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 0100007F:1F90 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 1
   1: 0100007F:1F91 0100007F:A000 01 00000000:00000000 00:00000000 00000000  1000        0 2
   2: 0200A8C0:1F92 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 3]]
local TCP6 = [[
  sl  local_address                         remote_address                        st
   0: 00000000000000000000000000000000:1F93 00000000000000000000000000000000:0000 0A 00000000:00000000]]

local function isTaken(port: number): boolean
  return ports.isTaken({ TCP, TCP6 }, "tcp", "127.0.0.1", port)
end

check("a port that listens is taken", isTaken(8080), true)
check("a connection is not a listener", isTaken(8081), false)
check("another address does not matter", isTaken(8082), false)
check("every address does", isTaken(8083), true)
check("a free port", isTaken(8084), false)

local STATUS = {
  BackendState = "Running",
  CertDomains = { "desktop.example.ts.net" },
  TUN = true,
  Self = { DNSName = "desktop.example.ts.net.", TailscaleIPs = { "fd7a:115c::1", "100.64.0.1" } },
}

local function reason(changed: { [string]: any }): tailnet.Reason?
  local status: { [string]: any } = table.clone(STATUS :: any)

  for key, value in changed do
    status[key] = value
  end

  local _, found = tailnet.node(status)

  return found
end

local node = tailnet.node(STATUS) :: tailnet.Node
check("a computer has a name and an address", node, { host = "desktop.example.ts.net", address = "100.64.0.1" })
check("nobody signed in", reason({ BackendState = "NeedsLogin" }), "tailscale_off")
check("no certificates", reason({ CertDomains = {} }), "tailscale_https")
check("no interface", reason({ TUN = false }), "tailscale_interface")
check("no answer", select(2, tailnet.node(nil)), "tailscale_off")

local PAGE = { host = node.host, port = 8443, target = "http://127.0.0.1:8080" }

local function serve(target: string): any
  return {
    TCP = { ["8443"] = { HTTPS = true } },
    Web = { [`{node.host}:8443`] = { Handlers = { ["/"] = { Proxy = target } } } },
  }
end

check("a free address", tailnet.conflict({}, PAGE, {}), nil)
check("the same room", tailnet.conflict(serve(PAGE.target), PAGE, {}), nil)
check("the page of somebody else", tailnet.conflict(serve("http://127.0.0.1:3000"), PAGE, {}), "taken")
check(
  "a page of the plugin from before",
  tailnet.conflict(
    serve("http://127.0.0.1:9090"),
    PAGE,
    { { host = node.host, port = 8443, target = "http://127.0.0.1:9090" } }
  ),
  nil
)
check("another protocol", tailnet.conflict({ TCP = { ["8443"] = { TCPForward = "x" } } }, PAGE, {}), "taken")
check("open to the internet", tailnet.conflict({ AllowFunnel = { [`{node.host}:8443`] = true } }, PAGE, {}), "funnel")
check(
  "a terminal that serves",
  tailnet.conflict({ Foreground = { a = { TCP = { ["8443"] = { HTTPS = true } } } } }, PAGE, {}),
  "taken"
)

check("ufw is in the way", tailnet.isBlocked({ NetfilterMode = 1 }, "# ufw\nENABLED=yes\n"), true)
check("Tailscale goes before ufw", tailnet.isBlocked({ NetfilterMode = 2 }, "ENABLED=yes"), false)
check("ufw is off", tailnet.isBlocked({ NetfilterMode = 1 }, "ENABLED=no"), false)
check("no ufw", tailnet.isBlocked({ NetfilterMode = 1 }, nil), false)

testing.finish()
