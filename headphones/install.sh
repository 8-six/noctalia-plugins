#!/usr/bin/env bash
# install.sh TARGET: builds headphonesd from the source beside this file as TARGET, unless it already is of this source.
# Writes each step as a line of JSON. Without a Go that can build it, it downloads one and removes it at the end.
set -euo pipefail
shopt -s extglob

go_version=1.27.5
declare -A archs=([x86_64]=amd64 [aarch64]=arm64)
declare -A checksums=(# from https://go.dev/dl
  [amd64]=174b28eaedab04ef98bf14ee72d24122d14f66fcde618c76028b61d9f88fff91
  [arm64]=6646f0fca41f88090aef3ebbfc2b93a80b33c329f16f8a140302809eea0ebbdb
)

target=$1
source=$(cd "$(dirname "$0")/headphonesd" && pwd)
work=$target.work

fingerprint=$(cd "$source" && LC_ALL=C && cat !(*_test).go go.mod go.sum | sha256sum)
[[ ! -x $target || $(cat "$target.source" 2>/dev/null) != "$fingerprint" ]] || exit 0

rm -rf "$work"
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT

build() {
  echo '{"step":"build"}'
  # -modcacherw lets the trap remove the modules.
  CGO_ENABLED=0 "$1" build -C "$source" -modcacherw -trimpath -buildvcs=false -ldflags='-s -w' -o "$work/headphonesd" .
}

download() {
  local arch=${archs[$(uname -m)]:?no Go for this processor}
  local archive=$work/go.tar.gz
  echo '{"step":"download"}'
  curl -fsSL --retry 3 -o "$archive" "https://go.dev/dl/go$go_version.linux-$arch.tar.gz"
  echo "${checksums[$arch]}  $archive" | sha256sum --check --quiet
  tar -C "$work" -xzf "$archive"
  export GOPATH=$work/path GOCACHE=$work/cache GOTOOLCHAIN=local
}

if ! command -v go >/dev/null || ! build go; then
  download
  build "$work/go/bin/go"
fi

mv "$work/headphonesd" "$target"
echo "$fingerprint" >"$target.source"
