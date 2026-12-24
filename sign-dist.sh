#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/cache
xcrun swiftc -target "$(uname -m)-apple-macosx15.0" -module-cache-path .build/cache src/Sources/Update{Key,s}.swift scripts/Release.swift -o .build/release-tool
.build/release-tool sign dist
