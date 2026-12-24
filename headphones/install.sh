#!/usr/bin/env bash
# install.sh TARGET: builds headphonesd from the source beside this file as TARGET, unless it already is of this source.
# It only uses a Go that is installed, and never downloads another. Exits with 3 when there is none, or an older one.
set -euo pipefail
shopt -s extglob

target=$1
source=$(cd "$(dirname "$0")/headphonesd" && pwd)
fresh=$target.new

fingerprint=$(cd "$source" && LC_ALL=C && cat !(*_test).go go.mod go.sum | sha256sum)
[[ ! -x $target || $(cat "$target.source" 2>/dev/null) != "$fingerprint" ]] || exit 0

# The shell of a desktop does not read .bashrc, where these are often added.
PATH=$PATH:/usr/local/go/bin:/home/linuxbrew/.linuxbrew/bin:$HOME/.local/bin:$HOME/.local/go/bin:$HOME/go/bin
PATH=$PATH:$HOME/.local/share/mise/shims:$HOME/.nix-profile/bin
export PATH GOTOOLCHAIN=local

wanted=$(sed -n 's/^go //p' "$source/go.mod")
found=$(go env GOVERSION 2>/dev/null) || exit 3
printf '%s\n' "$wanted" "${found#go}" | sort -CV || exit 3

echo '{"isBuilding":true}'
trap 'rm -f "$fresh"' EXIT
CGO_ENABLED=0 go build -C "$source" -trimpath -buildvcs=false -ldflags='-s -w' -o "$fresh" .
mv "$fresh" "$target"
echo "$fingerprint" >"$target.source"
