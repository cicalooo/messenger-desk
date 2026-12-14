#!/usr/bin/env bash
# Build scrcpy v5.1 with scrcpy-hooks.patch into build/ (not installed system-wide).
set -euo pipefail
cd "$(dirname "$0")"

TAG=v5.1
SERVER_SHA256=7adb82c9634e015df3b34d7eef44a2a0fde4cd2a5d302a886e438e47f15c1739
SRC=build/scrcpy
SERVER=build/scrcpy-server-$TAG

mkdir -p build
[[ -d $SRC ]] || git clone -q --depth 1 --branch "$TAG" https://github.com/Genymobile/scrcpy "$SRC"
git -C "$SRC" checkout -q -- app/src
git -C "$SRC" apply "$PWD/scrcpy-hooks.patch"

if [[ ! -f $SERVER ]]; then
    curl -fsSL -o "$SERVER.part" "https://github.com/Genymobile/scrcpy/releases/download/$TAG/scrcpy-server-$TAG"
    echo "$SERVER_SHA256  $SERVER.part" | sha256sum --check --quiet
    mv "$SERVER.part" "$SERVER"
fi

[[ -d $SRC/build ]] || meson setup "$SRC/build" "$SRC" --buildtype=release \
    -Dprebuilt_server="$PWD/$SERVER" -Dcompile_server=false
ninja -C "$SRC/build"
