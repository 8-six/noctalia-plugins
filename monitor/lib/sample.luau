--!strict
-- What the service measures at one moment. A share goes from 0 to 1, and nil means that there is no sensor.

local memory = require("./memory.luau")

export type Processor = {
  model: string,
  use: number,
  cores: { number },
  celsius: number?,
  megahertz: number?,
  load: number, -- average of the last minute
}

export type Graphics = { use: number?, celsius: number?, usedBytes: number?, totalBytes: number? }
-- The interface that leads to the Internet, and what it moved since the computer started.
export type Link = {
  interface: string,
  address: string?,
  megabits: number?, -- per second, of a cable
  receivedBytes: number,
  sentBytes: number,
}

export type Network = {
  received: number, -- bytes per second
  sent: number,
  link: Link?, -- only with the panel open
}
export type Mount = { path: string, filesystem: string, usedBytes: number, totalBytes: number }

-- The main disk, which holds the first of `mounts`, and the space on all of them.
export type Disks = {
  read: number, -- bytes per second
  written: number,
  activity: number, -- share of the time with something to do
  model: string?,
  celsius: number?, -- only with the panel open
  mounts: { Mount },
}

export type Sample = {
  uptimeSeconds: number,
  processor: Processor,
  memory: memory.Memory,
  graphics: Graphics?,
  network: Network,
  disks: Disks,
}

-- `sample` is nil while the shell's own monitor is off.
export type Snapshot = { sample: Sample?, processCount: number, threadCount: number }

return table.freeze({})
