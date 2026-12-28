#!/usr/bin/env bash
# install.sh TARGET: puts headphonesd at TARGET, unless what is there already is of the source beside this file. It
# unpacks the one in prebuilt/ when that is for this processor and of this source, and otherwise builds the source with
# a Go that is installed, never downloading one. Exits with 3 when Go is needed and there is none, or an older one.
# Without TARGET it prints which source this is, for `just prebuild`.
set -euo pipefail
shopt -s extglob

here=$(cd "$(dirname "$0")" && pwd)
source=$here/headphonesd
fingerprint=$(cd "$source" && LC_ALL=C && cat !(*_test).go go.mod go.sum | sha256sum)

if (($# == 0)); then
  echo "$fingerprint"
  exit
fi

target=$1
fresh=$target.new
packed=$here/prebuilt/headphonesd-$(uname -m).gz
[[ ! -x $target || $(cat "$target.source" 2>/dev/null) != "$fingerprint" ]] || exit 0

build() {
  # The shell of a desktop does not read .bashrc, where these are often added.
  PATH=$PATH:/usr/local/go/bin:/home/linuxbrew/.linuxbrew/bin:$HOME/.local/bin:$HOME/.local/go/bin:$HOME/go/bin
  PATH=$PATH:$HOME/.local/share/mise/shims:$HOME/.nix-profile/bin
  export PATH GOTOOLCHAIN=local

  local wanted found
  wanted=$(sed -n 's/^go //p' "$source/go.mod")
  found=$(go env GOVERSION 2>/dev/null) || exit 3
  printf '%s\n' "$wanted" "${found#go}" | sort -CV || exit 3

  echo '{"isBuilding":true}'
  CGO_ENABLED=0 go build -C "$source" -trimpath -buildvcs=false -ldflags='-s -w' -o "$fresh" .
}

trap 'rm -f "$fresh"' EXIT
if [[ -f $packed && $(cat "$here/prebuilt/source") == "$fingerprint" ]]; then
  gzip -dc "$packed" >"$fresh"
  chmod 755 "$fresh"
else
  build
fi
mv "$fresh" "$target"
echo "$fingerprint" >"$target.source"
