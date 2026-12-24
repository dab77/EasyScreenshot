#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./sign-dist.sh
bash scripts/upload.sh dist
