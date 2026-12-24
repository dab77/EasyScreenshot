#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if (( $# > 1 )) || [[ $# == 1 && "$1" != --check ]]; then
  echo 'Использование: ./publish.sh [--check]' >&2
  exit 2
fi
./make.sh
./sign-dist.sh
python3 render-changelog-html.py
python3 verify-release.py
if [[ $# == 1 ]]; then exit 0; fi
bash scripts/upload.sh dist
bash scripts/upload.sh landing
python3 verify-release.py --online
