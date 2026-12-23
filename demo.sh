#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bash build.sh
app="$HOME/Library/Caches/io.github.gilwilliams520-hash.codex-focus-bar/Codex 专注栏.app"
"$app/Contents/MacOS/CodexFocus" --demo "$PWD/build/demo"
