#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
read -r version build < VERSION
[[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ && "$build" =~ ^[1-9][0-9]*$ ]] || exit 2
case "${1:-}" in
  bump)
    IFS=. read -r major minor patch <<< "$version"
    printf '%s.%s.%d %d\n' "$major" "$minor" "$(( ${patch:-0} + 1 ))" "$((build + 1))" > VERSION
    cat VERSION
    exit ;;
  test) exec ./build.sh test ;;
  "") ;;
  *) exit 2 ;;
esac
./build.sh universal
mkdir -p dist
stage=$(mktemp -d .build/package.XXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/EasyScreenshot"
ditto build/EasyScreenshot.app "$stage/EasyScreenshot/EasyScreenshot.app"
ditto -c -k --keepParent --norsrc "$stage/EasyScreenshot" "$stage/EasyScreenshot.zip"
mv "$stage/EasyScreenshot.zip" dist/
printf '{"name":"EasyScreenshot","version":"%s","build":%d}\n' "$version" "$build" > dist/manifest.json
