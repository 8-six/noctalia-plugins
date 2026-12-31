--!strict

local imports = require("../lib/imports.luau")
local requests = require("../lib/requests.luau")
local snippets = require("../lib/snippets.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function request(changed: { [string]: string }): requests.Request
  local made: any = requests.new()

  for field, value in changed do
    made[field] = value
  end

  return made
end

local book = requests.book({
  environments = {
    { name = "local", values = "base = http://127.0.0.1:8000\ntoken=abc=1" },
    { name = "live", values = "base=x" },
  },
  environment = "local",
  requests = { "broken" },
})

check("a broken request becomes an empty one", book.requests, { requests.new() })
book.requests = {}

local values = requests.variables(book)
check("only the chosen environment counts", values, { base = "http://127.0.0.1:8000", token = "abc=1" })

local filled, missing =
  requests.filled(request({ url = "{{base}}/items/{{id}}", headers = "authorization: Bearer {{ token }}" }), values)
check("a variable takes its value", filled.url, "http://127.0.0.1:8000/items/{{id}}")
check("a header takes one too", filled.headers, "authorization: Bearer abc=1")
check("the names without a value are told", missing, { "id" })
check(
  "an address without a scheme gets https",
  (requests.filled(request({ url = " example.com " }), {})).url,
  "https://example.com"
)

local first = requests.save(book, request({ name = "a", folder = "shop" }))
local second = requests.save(book, request({ name = "b" }))
check("each new request has an id", { first, second }, { "1", "2" })
requests.save(book, request({ id = "1", name = "changed", folder = "shop" }))
check("saving again replaces", #book.requests, 2)
check("folders are sorted, and no folder is first", requests.folders(book)[1].requests[1].name, "b")
requests.remove(book, "1")
check("a removed one is gone", requests.find(book, "1"), nil)

check("a JSON body tells its type", requests.sentHeaders(request({ body = ' {"a":1}' })), {
  { name = "content-type", value = "application/json" },
})
check(
  "a type that is there stays",
  #requests.sentHeaders(request({ body = "[]", headers = "Content-Type: text/plain" })),
  1
)

local copied = imports.curl(
  [[curl 'https://example.com/a?b=1' -XPUT -H 'accept: */*' -b 'sid=1' --data-raw '{"a":1}' --compressed -o out.txt]]
)
check(
  "a copied command is read",
  copied,
  request({
    method = "PUT",
    url = "https://example.com/a?b=1",
    headers = "accept: */*\ncookie: sid=1",
    body = '{"a":1}',
  })
)
check("data makes a POST", (imports.curl("curl example.com -d a=1 -d b=2") :: requests.Request).body, "a=1&b=2")
check("another command is not one", imports.curl("wget example.com"), nil)

local har = imports.document({
  log = {
    entries = {
      {
        request = {
          method = "POST",
          url = "https://example.com/login?next=1",
          headers = {
            { name = ":path", value = "/login" },
            { name = "Host", value = "x" },
            { name = "a", value = "1" },
          },
          postData = { text = "u=1" },
        },
      },
    },
  },
}) :: imports.Found
check("a HAR entry has its name from the path", har.requests[1].name, "/login")
check("a HAR entry leaves out what curl adds", har.requests[1].headers, "a: 1")
check("a HAR entry has the body", har.requests[1].body, "u=1")

local document = imports.document({
  info = { title = "Shop" },
  servers = { { url = "https://example.com/v1" } },
  paths = { ["/items/{id}"] = { get = { summary = "One item" }, parameters = {} } },
}) :: imports.Found
check("an operation becomes a request", document.requests, {
  request({ method = "GET", folder = "Shop", name = "One item", url = "{{base}}/items/{{id}}" }),
})
check("the server is the base", document.base, "https://example.com/v1")
check("another document is nothing", imports.document({ a = 1 }), nil)

local sent = request({ method = "POST", url = "https://example.com/?a='b'", headers = "x-a: 1", body = 'a "b"\nc' })
check(
  "curl quotes for a shell",
  snippets.of("curl", sent),
  [[
curl -X POST 'https://example.com/?a='\''b'\''' \
  -H 'x-a: 1' \
  --data-raw 'a "b"
c']]
)
check(
  "Python escapes a quote",
  string.find(snippets.of("python", sent), [[data="a \"b\"\nc".encode()]], 1, true) ~= nil,
  true
)
check(
  "Python takes curl_cffi to look like a browser",
  string.sub(snippets.of("python", request({ target = "chrome146" })), 1, 29),
  "from curl_cffi import request"
)
check(
  "Go imports strings for a body only",
  string.find(snippets.of("go", request({ url = "https://example.com" })), "strings", 1, true),
  nil
)

testing.finish()
