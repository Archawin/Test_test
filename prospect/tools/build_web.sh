#!/usr/bin/env bash
# Export the web build and adapt it for artifact hosting:
# - engine .wasm split into two parts (per-file size limit), joined in the page
# - .pck embedded as base64 in pck.js (the host does not serve .pck)
set -euo pipefail
GODOT=${GODOT:-godot}
HERE=$(cd "$(dirname "$0")/.." && pwd)
OUT="$HERE/../build/web"
rm -rf "$OUT" && mkdir -p "$OUT"
"$GODOT" --headless --path "$HERE" --export-release "Web" "$OUT/index.html"
cd "$OUT"
split -b 20000000 -d index.wasm index.part
mv index.part00 index.part0.wasm && mv index.part01 index.part1.wasm && rm index.wasm
python3 "$HERE/tools/patch_web.py" "$OUT"
rm index.pck
