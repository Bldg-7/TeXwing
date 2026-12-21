#!/bin/bash
# Shared by the Xcode target and the standalone Swift build.
set -euo pipefail
if (( $# < 2 )); then
    echo "Usage: $0 OUTPUT_DIR arch [arch ...]" >&2
    exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
out=$1
shift
# Xcode launched from Finder doesn't source interactive shell profiles.
export PATH="$PATH:$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin"
if ! command -v cargo >/dev/null; then
    echo 'error: Rust와 Cargo가 필요합니다. https://rustup.rs 를 확인하세요.' >&2
    exit 1
fi
mkdir -p "$out"
out=$(cd "$out" && pwd)
cache="${TARGET_TEMP_DIR:-$out}/TeXwingCargo"
cd "$root/Native"
lib=libtexwing_core.a
parts=()
for arch in "$@"; do
    case "$arch" in
        arm64) target=aarch64-apple-darwin ;;
        x86_64) target=x86_64-apple-darwin ;;
        *) echo "error: 지원하지 않는 Rust 빌드 아키텍처 $arch" >&2; exit 1 ;;
    esac
    cargo build --locked --release --lib --target "$target" --target-dir "$cache"
    parts+=("$cache/$target/release/$lib")
done
# Keep the archive timestamp stable on incremental builds.
tmp=$(mktemp -d "$out/stage.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
if (( $# == 1 )); then
    cp "${parts[0]}" "$tmp/$lib"
else
    xcrun lipo -create "${parts[@]}" -output "$tmp/$lib"
fi
xcrun lipo "$tmp/$lib" -verify_arch "$@"
if ! cmp -s "$tmp/$lib" "$out/$lib"; then
    mv "$tmp/$lib" "$out/$lib"
fi
