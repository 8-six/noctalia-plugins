--!strict
-- A request as code: a curl command, Python or Go.

local commands = require("../shared/command.luau")
local requests = require("./requests.luau")

export type Language = "curl" | "python" | "go"

local M = { LANGUAGES = table.freeze({ "curl", "python", "go" } :: { Language }) }

-- Python and Go read the same escapes. Text outside of ASCII stays as it is.
local function literal(text: string): string
  local escaped = string.gsub(text, '[%c"\\]', function(letter)
    if letter == "\n" then
      return "\\n"
    elseif letter == '"' or letter == "\\" then
      return `\\{letter}`
    end

    return string.format("\\x%02x", string.byte(letter))
  end)

  return `"{escaped}"`
end

local function curl(request: requests.Request, headers: { requests.Header }): string
  local lines = { `curl {commands.quote(request.url)}` }

  if request.method ~= "GET" then
    lines[1] = `curl -X {request.method} {commands.quote(request.url)}`
  end

  for _, header in headers do
    table.insert(lines, `-H {commands.quote(`{header.name}: {header.value}`)}`)
  end

  if request.proxy ~= "" then
    table.insert(lines, `-x {commands.quote(request.proxy)}`)
  end

  if request.body ~= "" then
    table.insert(lines, `--data-raw {commands.quote(request.body)}`)
  end

  return table.concat(lines, " \\\n  ")
end

-- With a browser to look like it takes curl_cffi, whose calls are those of requests.
local function python(request: requests.Request, headers: { requests.Header }): string
  local lines = {
    if request.target == "" then "import requests" else "from curl_cffi import requests",
    "",
    "response = requests.request(",
    `    {literal(request.method)},`,
    `    {literal(request.url)},`,
  }

  if #headers > 0 then
    table.insert(lines, "    headers={")

    for _, header in headers do
      table.insert(lines, `        {literal(header.name)}: {literal(header.value)},`)
    end

    table.insert(lines, "    },")
  end

  if request.body ~= "" then
    table.insert(lines, `    data={literal(request.body)}.encode(),`)
  end

  if request.proxy ~= "" then
    local proxy = literal(request.proxy)
    table.insert(lines, `    proxies=\{"http": {proxy}, "https": {proxy}},`)
  end

  if request.target ~= "" then
    table.insert(lines, `    impersonate={literal(request.target)},`)
  end

  table.insert(lines, "    timeout=30,")
  table.insert(lines, ")")
  table.insert(lines, "print(response.status_code, response.text)")

  return table.concat(lines, "\n")
end

local function go(request: requests.Request, headers: { requests.Header }): string
  local hasBody, hasProxy = request.body ~= "", request.proxy ~= ""
  local lines = { "package main", "", "import (", '\t"fmt"', '\t"io"', '\t"log"', '\t"net/http"' }

  if hasProxy then
    table.insert(lines, '\t"net/url"')
  end

  if hasBody then
    table.insert(lines, '\t"strings"')
  end

  table.move({ ")", "", "func main() {" }, 1, 3, #lines + 1, lines)
  local body = if hasBody then `strings.NewReader({literal(request.body)})` else "nil"
  table.insert(lines, `\trequest, err := http.NewRequest({literal(request.method)}, {literal(request.url)}, {body})`)
  table.move({ "\tif err != nil {", "\t\tlog.Fatal(err)", "\t}" }, 1, 3, #lines + 1, lines)

  for _, header in headers do
    table.insert(lines, `\trequest.Header.Add({literal(header.name)}, {literal(header.value)})`)
  end

  table.insert(lines, "\tclient := http.DefaultClient")

  if hasProxy then
    table.insert(lines, `\tproxy, err := url.Parse({literal(request.proxy)})`)
    table.move({ "\tif err != nil {", "\t\tlog.Fatal(err)", "\t}" }, 1, 3, #lines + 1, lines)
    table.insert(lines, "\tclient = &http.Client{Transport: &http.Transport{Proxy: http.ProxyURL(proxy)}}")
  end

  table.insert(lines, "\tresponse, err := client.Do(request)")
  table.move({ "\tif err != nil {", "\t\tlog.Fatal(err)", "\t}" }, 1, 3, #lines + 1, lines)
  table.insert(lines, "\tdefer response.Body.Close()")
  table.insert(lines, "\tbody, err := io.ReadAll(response.Body)")
  table.move({ "\tif err != nil {", "\t\tlog.Fatal(err)", "\t}" }, 1, 3, #lines + 1, lines)
  table.insert(lines, "\tfmt.Println(response.StatusCode, string(body))")
  table.insert(lines, "}")

  return table.concat(lines, "\n")
end

local WRITERS: { [string]: (requests.Request, { requests.Header }) -> string } =
  { curl = curl, python = python, go = go }

function M.of(language: Language, request: requests.Request): string
  return WRITERS[language](request, requests.sentHeaders(request))
end

return table.freeze(M)
