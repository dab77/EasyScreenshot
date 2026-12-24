#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
python3 render-changelog-html.py
bash scripts/upload.sh landing
