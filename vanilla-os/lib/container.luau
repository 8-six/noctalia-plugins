--!strict
-- The container where `vso` keeps the packages that are not part of the system image.

export type Container = { isUpdating: boolean, result: ("updated" | "failed")?, endedAt: number? }

-- `vso native upgrade` waits for an answer to apt's question, so the plugin runs apt-get in the
-- container itself, the way Vanilla OS does in its own services.
local RUN = "vso native run --no-reset sudo"
local UPGRADE =
  "env DEBIAN_FRONTEND=noninteractive apt-get --assume-yes --option Dpkg::Options::=--force-confold upgrade"

return table.freeze({
  EXISTS = table.freeze({ "podman", "container", "exists", "apx-vso-native" }) :: { string },
  UPDATE = table.freeze({ "sh", "-c", `{RUN} apt-get update && {RUN} {UPGRADE}` }) :: { string },
})
