--!strict

local containers = require("../lib/containers.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check
local NOW = 1800000000000

local all = containers.read(
  table.concat({
    "problem permission denied while trying to connect",
    "engine podman",
    "container podman\t5c50\tapi\tlocalhost/api:dev\texited\tExited (1) 2 hours ago\t0.0.0.0:8111->80/tcp",
    "container podman\t5e03\tdb\tdocker.io/library/postgres:17\trunning\tUp 3 days\t0.0.0.0:5432->5432/tcp, [::]:5432->5432/tcp",
    "engine docker",
    "container docker\t2801\tfila\tredis:7\trunning\tUp About an hour (healthy)\t6379/tcp, 127.0.0.1:9000-9002->9000-9002/tcp",
    "container docker\t2802\tnovo\tredis:7\tcreated\tCreated\t",
    "something else",
  }, "\n"),
  NOW
)

check("both engines", all.engines, { "podman", "docker" })
check("what one of them said", all.problem, "permission denied while trying to connect")
check("those that run come first", { all.list[1].name, all.list[2].name, all.list[3].name }, { "db", "fila", "api" })
check("the short name of an image", all.list[1].image, "postgres:17")
check("Docker leaves out names", containers.shortImage("docker.io/library/alpine:3"), "alpine:3")
check("a port that shows twice", all.list[1].ports, { 5432 })
check("a range, and a port that is only inside", all.list[2].ports, { 9000, 9001, 9002 })
check("days", all.list[1].since, NOW - 3 * 86400000)
check("about an hour", all.list[2].since, NOW - 3600000)
check("how it ended", { all.list[3].code, all.list[3].since } :: any, { 1, NOW - 7200000 })
check("one that never ran", all.list[4].since, nil)

containers.addUse(
  all,
  "podman\tdb\t0.40%\t182MB / 16.87GB\ndocker\tdb\t9%\t1GB / 2GB\ndocker\tfila\t0.08%\t1.477MiB / 15GiB"
)
check("what it uses, of the right engine", { all.list[1].cpu, all.list[1].memory }, { "0.40%", "182MB" })
check("what one that stands still uses", all.list[3].cpu, nil)

check("those that stand still", containers.isIn(all.list[4], "stopped", ""), true)
check("by the image", containers.isIn(all.list[1], "running", "Postgres"), true)
check(
  "the name of a port",
  containers.byPort(all),
  { [5432] = "db", [9000] = "fila", [9001] = "fila", [9002] = "fila" }
)
check("one by its id", (containers.find(all, "2801") :: any).name, "fila")

check("colors go", containers.log("\27[32mINFO\27[0m\tready\nnext"), "INFO ready\nnext")
check("a bar that was drawn over", containers.log("10%\r100%"), "100%")
check("the end of a line of Windows", containers.log("ready\r\n"), "ready\n")

testing.finish()
