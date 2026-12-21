#!/bin/bash
# Local Developer ID export by default. Only --notarize PROFILE submits a ZIP to Apple.
# Nothing in this script publishes to the update server.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { printf '%s\n' "$*" >&2; exit 1; }
profile=""
if (( $# )); then
    [[ $# == 2 && "$1" == --notarize && -n "${2:-}" ]] || fail 'Usage: bash Tools/release.sh [--notarize PROFILE]'
    profile="$2"
fi
[[ ${TEAM_ID:-} =~ ^[A-Z0-9]{10}$ ]] || fail '조직의 TEAM_ID를 지정하세요.'
repo=${GITHUB_REPOSITORY:-Bldg-7/TeXwing}
[[ "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] ||
    fail '공개할 GitHub 저장소를 GITHUB_REPOSITORY=소유자/저장소 형식으로 지정하세요.'
releases="https://github.com/$repo/releases"
feed="$releases/latest/download/appcast.xml"

# Match a valid local identity and its private key, restricted to the requested team.
ids=$(security find-identity -v -p codesigning | awk -v team="$TEAM_ID" '
    /"Developer ID Application: / && index($0, "(" team ")\"") { print $2 }' | sort -u)
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    [[ $SIGN_IDENTITY =~ ^[a-fA-F0-9]{40}$ ]] && grep -Fxiq "$SIGN_IDENTITY" <<< "$ids" ||
        fail 'SIGN_IDENTITY가 지정한 조직의 Developer ID Application 인증서와 일치하지 않습니다.'
    ids=$SIGN_IDENTITY
fi
[[ -n "$ids" ]] || fail "$TEAM_ID 팀의 Developer ID Application 인증서와 개인 키가 필요합니다."
[[ $ids =~ ^[a-fA-F0-9]{40}$ ]] || fail '인증서가 여러 개이면 SIGN_IDENTITY에 인증서의 SHA-1 지문을 지정하세요.'

bin="${SPARKLE_BIN:-$(bash Tools/sparkle.sh)/bin}"
account=app.texwing.mac
for tool in generate_keys sign_update; do
    [[ -x "$bin/$tool" ]] || fail "Sparkle의 $tool 도구를 찾을 수 없습니다."
done
key=$("$bin/generate_keys" --account "$account" -p) ||
    fail '먼저 조직에서 관리하는 Sparkle 업데이트 서명 키를 준비하세요.'
[[ $key =~ ^[A-Za-z0-9+/]{43}=$ ]] && [[ $(printf %s "$key" | base64 -D | base64) == "$key" ]] ||
    fail 'Sparkle 공개 키를 확인하세요.'
[[ -z "${SPARKLE_PUBLIC_KEY:-}" || "$key" == "$SPARKLE_PUBLIC_KEY" ]] ||
    fail '지정한 공개 키와 키체인의 공개 키가 다릅니다.'

mkdir -p .build dist
tmp=$(mktemp -d "$PWD/.build/export.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
data="$PWD/.build/distribution"
archive="$tmp/TeXwing.xcarchive"
xcodebuild -project TeXwing.xcodeproj -scheme TeXwing -configuration Release \
    -onlyUsePackageVersionsFromResolvedFile -destination 'generic/platform=macOS' -derivedDataPath "$data" -archivePath "$archive" \
    DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$ids" \
    ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS="--timestamp" \
    SPARKLE_FEED_URL="$feed" SPARKLE_PUBLIC_KEY="$key" archive

# Xcode signs the nested Sparkle tools in the correct order during Developer ID export.
options="$tmp/ExportOptions.plist"
plutil -create xml1 "$options"
plutil -insert method -string developer-id "$options"
plutil -insert destination -string export "$options"
plutil -insert signingStyle -string manual "$options"
plutil -insert signingCertificate -string "$ids" "$options"
plutil -insert teamID -string "$TEAM_ID" "$options"
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$options" -exportPath "$tmp/export"
app="$tmp/export/TeXwing.app"
bash Tools/verify-native.sh "$app"
read_key() { plutil -extract "$1" raw -o - "$app/Contents/Info.plist"; }
build=$(read_key CFBundleVersion)
version=$(read_key CFBundleShortVersionString)
[[ $build =~ ^[0-9]+$ && $version =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || fail '빌드 번호와 버전을 확인하세요.'
[[ -d "$app/Contents/Frameworks/Sparkle.framework" && $(read_key SUFeedURL) == "$feed" &&
   $(read_key SUPublicEDKey) == "$key" && $(read_key SURequireSignedFeed) == true &&
   $(read_key SUVerifyUpdateBeforeExtraction) == true && $(read_key SURequireFeedBundleIdentifier) == true ]] ||
    fail '배포 앱의 Sparkle 설정이 일치하지 않습니다.'
codesign --verify --deep --strict "$app"
signature=$(codesign -dv --verbose=4 "$app" 2>&1)
grep -Fxq "TeamIdentifier=$TEAM_ID" <<< "$signature" &&
    grep -q '^Authority=Developer ID Application: ' <<< "$signature" &&
    grep -q '^Timestamp=' <<< "$signature" && grep -q 'flags=.*runtime' <<< "$signature" ||
    fail '배포 서명, 보안 타임스탬프 또는 강화된 런타임을 확인하세요.'

if [[ -n "$profile" ]]; then
    # The feed follows the latest release. Each enclosure stays pinned to a version.
    tag=${RELEASE_TAG:-v$version}
    [[ "$tag" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || fail 'GitHub Release 태그를 확인하세요.'
    ditto -c -k --keepParent "$app" "$tmp/submit.zip"
    if ! xcrun notarytool submit "$tmp/submit.zip" --keychain-profile "$profile" --wait --output-format plist > "$tmp/result.plist"; then
        cat "$tmp/result.plist" >&2
        fail '공증 요청에 실패했습니다.'
    fi
    plutil -p "$tmp/result.plist"
    [[ $(plutil -extract status raw -o - "$tmp/result.plist") == Accepted ]] || fail '공증이 승인되지 않았습니다.'
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    codesign --verify --deep --strict "$app"
    spctl --assess --type execute --verbose "$app"

    prefix="$releases/download/$tag/"
    updates="$tmp/updates"
    mkdir "$updates"
    zip="$updates/TeXwing-$version-$build.zip"
    xml="$updates/${feed##*/}"
    ditto -c -k --keepParent "$app" "$zip"
    source Tools/appcast.sh
    sparkle() { local tool=$1; shift; "$bin/$tool" --account "$account" "$@"; }
    write_appcast "$xml" "$zip" "$prefix" "$(read_key CFBundleIdentifier)" "$version" "$build" "$(read_key LSMinimumSystemVersion)"
    "$bin/sign_update" --account "$account" --verify "$xml"
    [[ $(xmllint --nonet --xpath 'string(/rss/channel/item[1]/enclosure/@url)' "$xml") == "$prefix${zip##*/}" ]] || fail '배포 파일 URL이 잘못되었습니다.'
    [[ $(xmllint --nonet --xpath 'string(/rss/channel/*[local-name()="bundleIdentifier"])' "$xml") == "$(read_key CFBundleIdentifier)" ]] || fail '번들 식별자가 다릅니다.'
    sig=$(xmllint --nonet --xpath 'string(/rss/channel/item[1]/enclosure/@*[local-name()="edSignature"])' "$xml")
    "$bin/sign_update" --account "$account" --verify "$zip" "$sig"
fi

out=$(mktemp -d "$PWD/dist/release-$build.XXXXXX")
mv "$app" "$out/"
if [[ -n "$profile" ]]; then mv "$updates" "$out/"; printf 'GitHub Release %s, tag %s\n' "$repo" "$tag"; else echo '로컬 서명만 완료했습니다. 공증 전에는 배포하지 마세요.'; fi
printf '결과 폴더 %s\n' "$out"
