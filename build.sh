#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/EasyScreenshot.app"
flags=(-O -whole-module-optimization)
if [[ "${1:-}" == test ]]; then
  app=".build/Tests.app"
  flags=(-D SELF_TEST)
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/cache
cp src/Info.plist "$app/Contents/"
cp src/Resources/AppIcon.icns src/Resources/*.png "$app/Contents/Resources/"
for lang in src/Resources/*.lproj; do
  mkdir -p "$app/Contents/Resources/${lang##*/}"
  plutil -convert binary1 -o "$app/Contents/Resources/${lang##*/}/Localizable.strings" "$lang/Localizable.strings"
done
bin="$app/Contents/MacOS/EasyScreenshot"
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx15.0" -module-cache-path .build/cache "${flags[@]}" src/Sources/*.swift -o "$bin"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ "${1:-}" == test ]]; then
  "$bin" --test "$PWD/.build/toolbar.png"
  "$bin" --check-shortcuts
fi
