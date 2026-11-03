#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build-p1.sh
open .build/p1/DockKeys.app
