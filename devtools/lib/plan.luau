--!strict
-- The command lines of mitmproxy and of the containers.

export type Engine = { name: string, user: string, group: string }
-- How to run a program: straight, or in a container that sees `folders` at the same place as here.
export type Runner = { path: string?, image: string?, engine: Engine? }
export type Capture = {
  data: string,
  private: string,
  authority: string,
  plugin: string,
  port: number, -- the first of the plugin, which has the page
  trusted: string, -- a file with more authorities to trust, or ""
}

local M = { CONTAINER = "noctalia-devtools", LABEL = "io.github.8-six.noctalia-devtools" }

-- What it writes belongs to the user in both engines: Podman maps the user into the container, and Docker is told.
function M.container(engine: Engine, image: string, program: string, folders: { string }, name: string?): { string }
  local command = {
    engine.name,
    "run",
    "--rm",
    "--interactive",
    "--network=host",
    "--security-opt=label=disable", -- SELinux would keep the folders of the user from it
    "--env=HOME=/tmp",
    `--label={M.LABEL}`,
    `--entrypoint={program}`,
  }

  if engine.name == "podman" then
    table.insert(command, "--userns=keep-id")
  end

  table.insert(command, `--user={engine.user}:{engine.group}`)

  if name then
    table.insert(command, `--name={name}`)
  end

  for _, folder in folders do
    table.insert(command, `--volume={folder}:{folder}`)
  end

  table.insert(command, image)

  return command
end

function M.run(runner: Runner, program: string, folders: { string }, arguments: { string }, name: string?): { string }
  local command = if runner.engine and runner.image
    then M.container(runner.engine, runner.image, program, folders, name)
    else { runner.path or program }

  return table.move(arguments, 1, #arguments, #command + 1, command)
end

function M.capture(runner: Runner, capture: Capture): { string }
  local arguments = {
    `--set=confdir={capture.authority}`,
    "--web-host=127.0.0.1",
    `--web-port={capture.port}`,
    `--mode=regular@127.0.0.1:{capture.port + 1}`,
    "--set=web_open_browser=false",
    "--set=stream_large_bodies=20m",
    `--scripts={capture.plugin}/bridge/bridge.py`,
    `--set=devtools_dir={capture.private}`,
  }
  local folders = { capture.data, `{capture.plugin}/bridge` }

  if capture.trusted ~= "" then
    table.insert(arguments, `--set=ssl_verify_upstream_trusted_ca={capture.trusted}`)
    table.insert(folders, capture.trusted)
  end

  return M.run(runner, "mitmweb", folders, arguments, M.CONTAINER)
end

return table.freeze(M)
