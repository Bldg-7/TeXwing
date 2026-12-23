#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
BUILD="$ROOT/.build"
mkdir -p "$BUILD"
STAGING="$(mktemp -d "$BUILD/stage.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
APP="$STAGING/TeXwing.app"
RES="$APP/Contents/Resources"
mkdir -p "$BUILD/cache" "$RES" "$APP/Contents/MacOS"
export CLANG_MODULE_CACHE_PATH="$BUILD/cache"
flags=(-swift-version 5 -module-cache-path "$BUILD/cache" -target arm64-apple-macosx26.0)
SPARKLE=$(bash Tools/sparkle.sh)
FW="$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64"
flags+=(-F "$FW")
testlink=(-Xlinker -rpath -Xlinker "$FW")
cp Info.plist "$APP/Contents/Info.plist"
# A local build must not poll a production repository.
plutil -remove SUFeedURL "$APP/Contents/Info.plist"
plutil -remove SUPublicEDKey "$APP/Contents/Info.plist"
cp XcodeResources/Rust-LICENSES.txt "$RES/"
cp XcodeResources/Sparkle-LICENSE.txt "$RES/Sparkle-LICENSE.txt"
cmp "$SPARKLE/LICENSE" "$RES/Sparkle-LICENSE.txt"
mkdir -p "$APP/Contents/Frameworks"
framework="$APP/Contents/Frameworks/Sparkle.framework"
ditto --norsrc "$FW/Sparkle.framework" "$framework"
cp XcodeResources/LaTeX.svg "$RES/LaTeX.svg"
cp -R XcodeResources/*.lproj "$RES/"
cp Vendor/MatTalX/LICENSE "$RES/MatTalX-LICENSE.txt"
bash Tools/build-native.sh "$BUILD/native" arm64
flags+=(-import-objc-header "$ROOT/Native/include/TeXwingCore.h" "$BUILD/native/libtexwing_core.a" -Xlinker -dead_strip)
xcrun swiftc "${flags[@]}" Sources/Localization.swift Sources/Engine.swift Tests/EngineTests.swift -o "$BUILD/Tests"
"$BUILD/Tests"
# Link JavaScriptCore only in the independent compatibility test.
bash Tests/NativeParity/run.sh "$BUILD/native/libtexwing_core.a"
xcrun swiftc "${flags[@]}" "${testlink[@]}" Sources/Localization.swift Sources/Engine.swift Sources/Updates.swift Sources/InputSources.swift Sources/GlobalShortcut.swift Tests/ShortcutTests.swift -o "$BUILD/ShortcutTests"
"$BUILD/ShortcutTests"
bash Tools/build-input-method.sh "$APP/Contents/Helpers" "$BUILD/native/libtexwing_core.a" arm64
xcrun swiftc "${flags[@]}" -D TEXWING_INPUT_METHOD -D TEST_INPUT_METHOD \
    Sources/Localization.swift Sources/Engine.swift InputMethod/*.swift Tests/InputMethodTests.swift Tests/CandidatePlacementTests.swift -o "$BUILD/InputMethodTests"
"$BUILD/InputMethodTests"
"$BUILD/InputMethodTests" -romanLetters YES -automaticOperatorSpacing NO
xcrun swiftc "${flags[@]}" Sources/Localization.swift Sources/InputSources.swift Tests/InputSourceTests.swift -o "$BUILD/InputSourceTests"
"$BUILD/InputSourceTests" "$APP/Contents/Helpers/TeXwingInput.app"
xcrun swiftc "${flags[@]}" "${testlink[@]}" Sources/Updates.swift Tests/UpdateTests.swift -o "$BUILD/UpdateTests"
"$BUILD/UpdateTests" Info.plist
# Start the production controller inside an isolated bundle. Never poll a real repository.
testapp="$STAGING/UpdaterTest.app"
plist="$testapp/Contents/Info.plist"
mkdir -p "$testapp/Contents/MacOS"
cp "$BUILD/UpdateTests" "$testapp/Contents/MacOS/TeXwing"
cp Info.plist "$plist"
plutil -replace CFBundleIdentifier -string "app.texwing.update-test.$(uuidgen)" "$plist"
plutil -replace SUFeedURL -string https://github.com/example/TeXwing/releases/latest/download/appcast.xml "$plist"
plutil -replace SUPublicEDKey -string AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8= "$plist"
plutil -replace SUEnableAutomaticChecks -bool NO "$plist"
codesign --force --timestamp=none --sign - "$testapp"
"$testapp/Contents/MacOS/TeXwing" --configured
if [[ ! -f "$RES/TeXwing.icns" || Tools/MakeIcon.swift -nt "$RES/TeXwing.icns" ]]; then
    xcrun swift -module-cache-path "$BUILD/cache" Tools/MakeIcon.swift "$RES/TeXwing.icns"
fi
printf '%s\n' '["AppIntent","AppShortcutsProvider","AppEntity","AppEnum","EntityQuery","EntityStringQuery"]' > "$BUILD/protocols.json"
sources=("$ROOT"/Sources/*.swift)
xcrun swiftc "${flags[@]}" "${testlink[@]}" -D TEST_INTENTS "${sources[@]}" Tests/SpotlightTests.swift -o "$BUILD/SpotlightTests"
"$BUILD/SpotlightTests"
xcrun swiftc "${flags[@]}" "${testlink[@]}" -D TEST_INTENTS "${sources[@]}" Tests/PaletteTests.swift -o "$BUILD/PaletteTests"
"$BUILD/PaletteTests" "$RES/LaTeX.svg"
xcrun swiftc "${flags[@]}" -Xlinker -rpath -Xlinker @executable_path/../Frameworks -O -whole-module-optimization -module-name TeXwing \
    -const-gather-protocols-list "$BUILD/protocols.json" \
    -emit-const-values-path "$BUILD/TeXwing.swiftconstvalues" \
    "${sources[@]}" -o "$APP/Contents/MacOS/TeXwing"
bash extract-intents.sh "$APP" "$BUILD/TeXwing.swiftconstvalues" "${sources[@]}"
# Run in isolated processes so Foundation selects the language before loading any strings.
localized="$STAGING/LocalizationTests.app/Contents"
mkdir -p "$localized/MacOS"
cp "$APP/Contents/Info.plist" "$localized/"
plutil -replace CFBundleIdentifier -string "app.texwing.localization-test.$(uuidgen)" "$localized/Info.plist"
# Keep the offscreen AppKit tests out of the Dock and the menu bar.
plutil -remove LSUIElement "$localized/Info.plist"
plutil -insert LSBackgroundOnly -bool true "$localized/Info.plist"
cp -R "$RES" "$localized/Resources"
xcrun swiftc "${flags[@]}" "${testlink[@]}" -D TEST_INTENTS "${sources[@]}" Tests/LocalizationTests.swift -o "$localized/MacOS/TeXwing"
for language in ko en ja zh-Hans zh-Hant; do
    "$localized/MacOS/TeXwing" "$language" -AppleLanguages "($language)"
done
"$localized/MacOS/TeXwing" zh-Hans -AppleLanguages '(zh-CN)'
"$localized/MacOS/TeXwing" zh-Hant -AppleLanguages '(zh-TW)'
"$localized/MacOS/TeXwing" en -AppleLanguages '(fr)'
bash Tools/verify-native.sh "$APP"
# Distribution builds use Xcode export in Tools/release.sh, never this development path.
codesign --force --timestamp=none --sign "${SIGN_IDENTITY:--}" "$framework"
if [[ "${SIGN_IDENTITY:--}" == "-" ]]; then
    # Ad-hoc executables have no Team ID for hardened runtime library validation.
    codesign --force --timestamp=none --sign - "$APP"
else
    codesign --force --timestamp=none --options runtime --sign "$SIGN_IDENTITY" "$APP"
fi
codesign --verify --strict --verbose "$APP"
if [[ "${SIGN_IDENTITY:--}" != "-" ]]; then
    team="$(codesign -dv --verbose=4 "$APP" 2>&1 | awk -F= '/^TeamIdentifier=/ { print $2 }')"
    if ! [[ "$team" =~ ^[A-Z0-9]{10}$ ]]; then
        echo '서명된 앱의 Apple Team ID를 확인할 수 없습니다.' >&2
        exit 1
    fi
    echo 'Apple Team ID 확인 완료'
else
    echo '임시 서명 빌드입니다. 단축어와 Spotlight의 앱 통신이 실패할 수 있습니다.'
fi
out="$ROOT/dist"
if [[ "${SIGN_IDENTITY:--}" == "-" ]]; then out="$out/Local"; fi
mkdir -p "$out"
if [[ -e "$out/TeXwing.app" ]]; then
    mv "$out/TeXwing.app" "$STAGING/previous.app"
fi
if ! mv "$APP" "$out/TeXwing.app"; then
    if [[ -e "$STAGING/previous.app" ]]; then
        mv "$STAGING/previous.app" "$out/TeXwing.app"
    fi
    exit 1
fi
codesign --verify --strict "$out/TeXwing.app"
printf 'Built %s\n' "$out/TeXwing.app"
