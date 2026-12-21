#!/bin/bash
# Resolve the same verified binary distribution as Xcode for the standalone Swift tests.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.0
digest=f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15
name=Sparkle-for-Swift-Package-Manager.zip
url="https://github.com/sparkle-project/Sparkle/releases/download/$version/$name"
mkdir -p .build
out="$PWD/.build/Sparkle-$version"
zip="$out.zip"
cache="$HOME/Library/Caches/org.swift.swiftpm/artifacts/https___github_com_sparkle_project_Sparkle_releases_download_2_11_0_Sparkle_for_Swift_Package_Manager_zip"
if [[ -f "$cache" ]]; then zip="$cache"; fi
if [[ ! -f "$zip" ]]; then
    curl --fail --location --proto '=https' --proto-redir '=https' "$url" -o "$zip.part"
    mv "$zip.part" "$zip"
fi
[[ $(shasum -a 256 "$zip" | awk '{print $1}') == "$digest" ]] || { echo 'Sparkle package checksum mismatch.' >&2; exit 1; }
if [[ ! -e "$out/.verified-$digest" ]]; then
    tmp=$(mktemp -d "$PWD/.build/sparkle.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    ditto -x -k "$zip" "$tmp"
    test -x "$tmp/bin/generate_appcast"
    test -f "$tmp/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Sparkle"
    touch "$tmp/.verified-$digest"
    if [[ -e "$out" ]]; then mv "$out" "$out.previous.$$"; fi
    mv "$tmp" "$out"
fi
printf '%s\n' "$out"
