#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
framework="$PWD/.build/Sparkle-2.11.0/Sparkle.xcframework/macos-arm64_x86_64"
library="$PWD/.build/native/libtexwing_core.a"
if [[ ! -d "$framework/Sparkle.framework" || ! -f "$library" ]]; then
    echo 'Run bash build.sh from the project root first.' >&2
    exit 1
fi

work=$(mktemp -d "$PWD/.build/memory.XXXXXX")
trap 'rm -rf "$work"' EXIT
cp XcodeResources/LaTeX.svg "$work/"
xcrun swiftc -swift-version 5 -module-cache-path "$work/cache" \
    -target arm64-apple-macosx26.0 -D TEST_INTENTS -O -whole-module-optimization \
    -F "$framework" -Xlinker -rpath -Xlinker "$framework" -Xlinker -dead_strip \
    -import-objc-header Native/include/TeXwingCore.h "$library" \
    -module-name MeasurePalette Sources/*.swift Tests/Memory/MeasurePalette.swift \
    -o "$work/MeasurePalette"

echo 'run,path,base,spotlight90,spotlight_idle,palette90,palette450,palette_idle,hits'
for trial in 1 2 3 4 5; do
    for mode in mixed direct; do
        result=$("$work/MeasurePalette" "--$mode" -romanLetters NO -automaticOperatorSpacing YES)
        printf '%s,%s,%s\n' "$trial" "$mode" "$result"
    done
done
