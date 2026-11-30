#!/usr/bin/env bash
# Regenerate BestShot.xcodeproj from project.yml, then normalize it to Xcode's own format.
# Usage: scripts/generate_project.sh          (needs `xcodegen` on PATH: brew install xcodegen)
#        XCODEGEN=/path/to/xcodegen scripts/generate_project.sh
set -euo pipefail
cd "$(dirname "$0")/.."
"${XCODEGEN:-xcodegen}" generate --spec project.yml
python3 scripts/normalize_xcodeproj.py
