#!/bin/zsh
# Draws the usage panel to PNG files in build/renders/ without opening a window,
# for pull request screenshots. Uses stand-in data only.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build --product AIMeter >/dev/null
bin=$(swift build --show-bin-path)
out=build/renders
mkdir -p "$out" build/render-panel

sources=(Sources/AIMeter/*.swift(N))
sources=(${sources:#*/AIMeterApp.swift})

swiftc -parse-as-library -module-name AIMeterRender \
    -I "$bin/Modules" -I "$bin" -L "$bin" -F "$bin" \
    -framework Sparkle -Xlinker -rpath -Xlinker "$bin" \
    "$bin/AIMeterCore.o" \
    "${sources[@]}" scripts/render-panel/main.swift \
    -o build/render-panel/render

build/render-panel/render "$out"
