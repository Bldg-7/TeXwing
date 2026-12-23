#!/bin/bash
# Build a separately signed IMK server. Do not register it at build or launch time.
set -euo pipefail
cd "$(dirname "$0")/.."
helpers=$1
library=$2
shift 2
mkdir -p "$helpers"
stage=$(mktemp -d "${TARGET_TEMP_DIR:-$PWD/.build}/ime.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/TeXwingInput.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
cp InputMethod/Info.plist "$app/Contents/"
for key in CFBundleVersion CFBundleShortVersionString; do
    plutil -insert "$key" -string "$(plutil -extract "$key" raw -o - Info.plist)" "$app/Contents/Info.plist"
done
cp InputMethod/TeXwingInputTemplate.tiff XcodeResources/{TeXwing.icns,Rust-LICENSES.txt,MatTalX-LICENSE.txt} "$resources/"
for locale in XcodeResources/*.lproj; do
    dest="$resources/${locale##*/}"
    mkdir -p "$dest"
    cp "$locale"/{Symbols,Localizable}.strings InputMethod/InfoPlist.strings "$dest/"
done
binaries=()
for arch in "$@"; do
    bin="$stage/TeXwingInput-$arch"
    xcrun swiftc -swift-version 5 -target "$arch-apple-macosx26.0" -D TEXWING_INPUT_METHOD \
        -module-cache-path "${CLANG_MODULE_CACHE_PATH:-$stage/cache}" -O -whole-module-optimization \
        -module-name TeXwingInput -import-objc-header Native/include/TeXwingCore.h \
        Sources/Localization.swift Sources/Engine.swift InputMethod/*.swift "$library" \
        -Xlinker -dead_strip -o "$bin"
    binaries+=("$bin")
done
xcrun lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/TeXwingInput"
identity="${EXPANDED_CODE_SIGN_IDENTITY:-${SIGN_IDENTITY:--}}"
options=(--timestamp=none)
if [[ "$identity" != "-" ]]; then
    options+=(--options runtime)
    if [[ "${OTHER_CODE_SIGN_FLAGS:-}" == *--timestamp* ]]; then options=(--options runtime --timestamp); fi
fi
codesign --force "${options[@]}" --sign "$identity" "$app"
if [[ -e "$helpers/TeXwingInput.app" ]]; then mv "$helpers/TeXwingInput.app" "$stage/previous.app"; fi
mv "$app" "$helpers/"
