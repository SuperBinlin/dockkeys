#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -n "$(git status --porcelain)" ]]; then
 echo "Commit or stash changes before preparing a traceable beta." >&2; exit 1
fi
mkdir -p .build/beta-checks
swift test --arch arm64 > .build/beta-checks/tests.txt 2>&1
bash Scripts/build-p1.sh release
python3 Scripts/package-beta.py
