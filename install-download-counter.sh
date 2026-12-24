#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/host.sh
COPYFILE_DISABLE=1 tar --no-xattrs -C server -cf - setup.sh locations.conf counter.conf counter.py easyscreenshot-downloads.service |
  ssh -o BatchMode=yes "$host" 'set -eu; tmp=$(mktemp -d); tar -xf - -C "$tmp"; bash "$tmp/setup.sh"; rm -rf "$tmp"'
