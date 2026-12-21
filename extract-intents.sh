#!/bin/bash
# Run after swiftc and before signing, with the exact source paths passed to swiftc.
set -euo pipefail

if (( $# < 3 )); then
    echo "Usage: $0 TeXwing.app TeXwing.swiftconstvalues source.swift [...]" >&2
    exit 2
fi
resources="$1/Contents/Resources"
constants=$2
shift 2
if [[ ! -s "$constants" ]]; then
    echo "Missing Swift constants: $constants" >&2
    exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/texwing-metadata.XXXXXX")
trap 'rm -rf "$work"' EXIT
printf '%s\n' "$@" > "$work/sources"
printf '%s\n' "$constants" > "$work/constants"

processor=$(xcrun --find appintentsmetadataprocessor)
sdk=$(xcrun --sdk macosx --show-sdk-path)
build=$(xcodebuild -version | awk '/Build version/ {print $3}')
"$processor" \
    --module-name TeXwing \
    --toolchain-dir "${processor%/usr/bin/*}" \
    --sdk-root "$sdk" \
    --xcode-version "$build" \
    --platform-family macOS \
    --deployment-target 26.0 \
    --target-triple arm64-apple-macosx26.0 \
    --source-file-list "$work/sources" \
    --swift-const-vals-list "$work/constants" \
    --deployment-aware-processing \
    --output "$work"

metadata="$work/Metadata.appintents"
if [[ ! -s "$metadata/extract.actionsdata" ]]; then
    echo "Xcode did not generate Spotlight action metadata." >&2
    exit 1
fi
# A missing query conformance can otherwise leave a searchable action with no candidates.
for key in actions.OpenTeXwingIntent actions.CopyTeXwingIntent actions.FindTeXwingSymbolIntent \
           entities.TeXwingSymbol queries.TeXwingSymbolQuery autoShortcuts.3 \
           actions.LiveTeXwingIntent entities.TeXwingExpression queries.TeXwingExpressionQuery; do
    plutil -extract "$key" json -o - "$metadata/extract.actionsdata" >/dev/null
done
test "$(plutil -extract actions.LiveTeXwingIntent.parameters.0.dynamicOptionsSupport raw -o - "$metadata/extract.actionsdata")" = 2
mkdir -p "$resources"
ditto "$metadata" "$resources/Metadata.appintents"
