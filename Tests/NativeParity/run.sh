#!/bin/bash
set -euo pipefail

if [[ $# -lt 1 || ! -f "$1" ]]; then
    echo "Usage: $0 path/to/libtexwing_core.a [--probe] [--verbose]" >&2
    exit 2
fi
library="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
shift
for option in "$@"; do
    case "$option" in
        --probe|--verbose) ;;
        *) echo "Unknown option $option" >&2; exit 2 ;;
    esac
done
cd "$(dirname "$0")/../.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/TeXwingParity.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT

bash Tools/bundle.sh "$scratch/Math.js"
xcrun swiftc -swift-version 5 -O \
    -module-cache-path "$PWD/.build/cache" \
    -import-objc-header Native/include/TeXwingCore.h \
    Sources/Localization.swift Sources/Engine.swift Tests/NativeParity/{Oracle,Parity}.swift \
    "$library" -o "$scratch/parity"
"$scratch/parity" "$scratch/Math.js" "$@"
