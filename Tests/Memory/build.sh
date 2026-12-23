#!/bin/bash
set -euo pipefail
root="$1"
baseline="$2"
flavor="$3"
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/cache"
mkdir -p cache "$flavor"
fw="$root/.build/Sparkle-2.11.0/Sparkle.xcframework/macos-arm64_x86_64"
test -d "$fw/Sparkle.framework"
cp "$root/XcodeResources/LaTeX.svg" "$flavor/"
flags=(-swift-version 5 -module-cache-path "$PWD/cache" -target arm64-apple-macosx26.0 -D TEST_INTENTS -O -whole-module-optimization -Xlinker -dead_strip -F "$fw" -Xlinker -rpath -Xlinker "$fw")
sources=()
for f in "$root"/Sources/*.swift; do
    if [[ "$f" != */Engine.swift ]]; then sources+=("$f"); fi
done
case "$flavor" in
js) cp "$baseline/Math.js" "$flavor/"
    flags+=(-D JS_BASELINE)
    sources+=("$baseline/Engine.swift") ;;
rust) sources+=("$root/Sources/Engine.swift")
      flags+=(-import-objc-header "$root/Native/include/TeXwingCore.h" "$4") ;;
*) exit 2 ;;
esac
xcrun swiftc "${flags[@]}" -module-name MeasurePalette "${sources[@]}" MeasurePalette.swift -o "$flavor/MeasurePalette"
