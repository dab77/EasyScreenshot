#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
read -r version build < VERSION
[[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ && "$build" =~ ^[1-9][0-9]*$ ]] || exit 2
app="build/EasyScreenshot.app"
flags=(-O -whole-module-optimization)
if [[ "${1:-}" == test ]]; then
  app=".build/Tests.app"
  flags=(-D SELF_TEST)
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/cache
cp src/Info.plist "$app/Contents/"
plutil -insert CFBundleVersion -string "$build" "$app/Contents/Info.plist"
plutil -insert CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
cp src/Resources/ClipShelf-LICENSE src/Resources/AppIcon.icns src/Resources/*.png "$app/Contents/Resources/"
for lang in src/Resources/*.lproj; do
  mkdir -p "$app/Contents/Resources/${lang##*/}"
  plutil -convert binary1 -o "$app/Contents/Resources/${lang##*/}/Localizable.strings" "$lang/Localizable.strings"
done
bin="$app/Contents/MacOS/EasyScreenshot"
archs=($(uname -m))
if [[ "${1:-}" == universal ]]; then archs=(arm64 x86_64); fi
bins=()
for arch in "${archs[@]}"; do
  out=".build/EasyScreenshot-$arch"
  xcrun swiftc -swift-version 5 -target "$arch-apple-macosx15.0" -module-cache-path .build/cache "${flags[@]}" src/Sources/*.swift -o "$out"
  bins+=("$out")
done
xcrun lipo -create "${bins[@]}" -output "$bin"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ "${1:-}" == test ]]; then
  "$bin" --test "$PWD/.build/toolbar.png"
  "$bin" --check-shortcuts
fi
