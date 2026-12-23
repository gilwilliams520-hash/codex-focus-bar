#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bash build.sh
app="$PWD/.build/Codex 专注栏.app"
"$app/Contents/MacOS/CodexFocus" --demo "$PWD/build/demo"
