#!/bin/bash
# Check direct dependencies in every architecture, including Xcode's debug dylib.
set -euo pipefail
app=$1
binary="$app/Contents/MacOS/TeXwing"
helper="$app/Contents/Helpers/TeXwingInput.app"
ime="$helper/Contents/MacOS/TeXwingInput"
test -x "$ime"
test "$(plutil -extract InputMethodServerControllerClass raw -o - "$helper/Contents/Info.plist")" = TeXwingInputController
files=("$binary" "$ime")
if [[ -f "$binary.debug.dylib" ]]; then files+=("$binary.debug.dylib"); fi
deps=$(xcrun otool -arch all -L "${files[@]}")
scripts=$(find "$app/Contents/Resources" "$helper/Contents/Resources" \
    \( -iname '*.js' -o -iname '*.cjs' -o -iname '*.mjs' \) -print -quit)
if [[ "$deps" == *JavaScriptCore.framework/* || -n "$scripts" ]]; then
    echo 'error: 앱에 이전 JavaScript 변환 엔진이 남아 있습니다.' >&2
    exit 1
fi
