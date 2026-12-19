#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/RattleFold.app"
if [[ -x "$app/Contents/MacOS/RattleFold" ]]; then "$app/Contents/MacOS/RattleFold" --check; fi
./build.sh
"$app/Contents/MacOS/RattleFold" --check
exec open "$app"
