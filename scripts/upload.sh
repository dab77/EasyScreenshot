#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/host.sh
case "$1" in
  dist) files=(EasyScreenshot.zip manifest.json) ;;
  landing) files=(icon.png style.css downloads.js ClipShelf-LICENSE changelog.html index.html) ;;
  *) exit 2 ;;
esac
COPYFILE_DISABLE=1 tar --no-xattrs -C "$1" -cf - "${files[@]}" |
  ssh -o BatchMode=yes "$host" "set -eu
    cd /var/www/easyscreenshot
    if [ '$1' = dist ]; then cd dist; fi
    tmp=\$(mktemp -d .upload.XXXXXXXX)
    trap 'rm -rf \"\$tmp\"' EXIT
    tar -xf - -C \"\$tmp\"
    chmod 644 \"\$tmp\"/*
    for file in ${files[*]}; do mv \"\$tmp/\$file\" .; done"
