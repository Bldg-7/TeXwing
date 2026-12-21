#!/bin/bash
# Offline Sparkle 2.11 smoke test. No Keychain operations, signing identities or network.
set +x
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
fail() { printf '%s\n' "$*" >&2; exit 1; }

source Tools/appcast.sh
mode=release
if (( $# )); then
    [[ $# == 1 && "$1" == --generate-appcast ]] || fail 'Usage: bash Tests/VerifyAppcast.sh [--generate-appcast]'
    mode=generated
fi
if [[ -z "${SPARKLE_BIN:-}" ]]; then
    for candidate in .build/Sparkle-2.11.0/bin .build/distribution/SourcePackages/artifacts/sparkle/Sparkle/bin \
        "$HOME"/Library/Developer/Xcode/DerivedData/TeXwing-*/SourcePackages/artifacts/sparkle/Sparkle/bin; do
        if [[ -x "$candidate/generate_appcast" ]]; then SPARKLE_BIN="$candidate"; break; fi
    done
fi
[[ -n "${SPARKLE_BIN:-}" && -x "$SPARKLE_BIN/generate_appcast" && -x "$SPARKLE_BIN/sign_update" ]] ||
    fail 'Set SPARKLE_BIN to the bin folder in the Sparkle 2.11.0 distribution.'
bin=$(cd "$SPARKLE_BIN" && pwd)
mkdir -p .build
work=$(mktemp -d "$PWD/.build/test-appcast.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"

# Keep the temporary test seed in memory and supply it only over stdin.
seed=$(xcrun swift -module-cache-path "$work/cache" -e '
    import CryptoKit
    import Foundation
    let key = Curve25519.Signing.PrivateKey()
    try key.publicKey.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: "public.key"))
    print(key.rawRepresentation.base64EncodedString())
')
[[ -n "$seed" && -s public.key ]] || fail 'Could not generate test keys.'
sparkle() {
    local tool="$1"
    shift
    printf '%s\n' "$seed" | HOME="$work" CFFIXED_USER_HOME="$work" TMPDIR="$work/" "$bin/$tool" --ed-key-file - "$@"
}

id=app.texwing.mac.test
releases=https://github.com/example/TeXwing/releases
feed="$releases/latest/download/appcast.xml"
app="$work/Test.app"
plist="$app/Contents/Info.plist"
updates="$work/updates"
zip="$updates/TeXwing-0.1.0-42.zip"
xml="$updates/appcast.xml"
mkdir -p "$app/Contents/MacOS" "$updates"
printf 'int main(void) { return 0; }\n' | xcrun clang -x c - -o "$app/Contents/MacOS/Test"
plutil -create xml1 "$plist"
plutil -insert CFBundleName -string Test "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleExecutable -string Test "$plist"
plutil -insert CFBundleIdentifier -string "$id" "$plist"
plutil -insert CFBundleShortVersionString -string 0.1.0 "$plist"
plutil -insert CFBundleVersion -string 42 "$plist"
plutil -insert LSMinimumSystemVersion -string 26.0 "$plist"
plutil -insert SUFeedURL -string "$feed" "$plist"
plutil -insert SUPublicEDKey -string "$(cat public.key)" "$plist"
for setting in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction; do
    plutil -insert "$setting" -bool YES "$plist"
done
codesign --force --timestamp=none --sign - "$app"
ditto -c -k --keepParent "$app" "$zip"

read_xml() { xmllint --nonet --xpath "string(/rss/channel/$1)" "$xml"; }
for prefix in "${feed%/*}/" "$releases/download/v0.1.0/"; do
    rm -f "$xml"
    if [[ "$mode" == generated ]]; then
        sparkle generate_appcast --download-url-prefix "$prefix" -o "$xml" "$updates"
    else
        write_appcast "$xml" "$zip" "$prefix" "$id" 0.1.0 42 26.0
    fi
    sparkle sign_update --verify "$xml"
    [[ $(read_xml '*[local-name()="bundleIdentifier"]') == "$id" ]] || fail 'Incorrect feed bundle ID.'
    [[ $(read_xml 'item[1]/*[local-name()="version"]') == 42 ]] || fail 'Incorrect build.'
    [[ $(read_xml 'item[1]/enclosure/@url') == "$prefix${zip##*/}" ]] || fail 'Incorrect archive URL.'
    [[ $(read_xml 'item[1]/enclosure/@length') == "$(stat -f %z "$zip")" ]] || fail 'Incorrect archive length.'
    sig=$(read_xml 'item[1]/enclosure/@*[local-name()="edSignature"]')
    [[ -n "$sig" ]] || fail 'Missing archive signature.'
    sparkle sign_update --verify "$zip" "$sig"
done

# Same-length feed edit and a modified ZIP must fail for signature reasons.
sed 's/app\.texwing\.mac\.test/app.texwing.mac.fake/' "$xml" > changed.xml
printf X >> "$zip"
expect_rejection() {
    if sparkle sign_update --verify "$@" > rejection.log 2>&1; then
        fail "Tampered file accepted: $1"
    fi
    grep -q 'failed to pass signing verification' rejection.log || fail 'Unexpected verification error.'
}
expect_rejection changed.xml
expect_rejection "$zip" "$sig"
echo "Sparkle signed appcast ($mode XML), bundle ID, GitHub Releases URLs, ZIP and tamper checks passed."
