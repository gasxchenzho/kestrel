#!/bin/bash
# Makes Resources/AppIcon.icns and docs/icon.png from docs/art-icon.html (needs Google Chrome).
#   bash scripts/make-icon.sh          (CHROME=/path/to/chrome to use another browser)
set -euo pipefail
cd "$(dirname "$0")/.."
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
"$CHROME" --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 \
  --force-device-scale-factor=1 --user-data-dir="$TMP/profile" --window-size=1024,1024 \
  --screenshot="$TMP/icon-1024.png" "file://$PWD/docs/art-icon.html" >/dev/null 2>&1
SET="$TMP/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
  sips -z $size $size "$TMP/icon-1024.png" --out "$SET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$TMP/icon-1024.png" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
sips -z 256 256 "$TMP/icon-1024.png" --out docs/icon.png >/dev/null
cp "$TMP/icon-1024.png" docs/icon-1024.png
echo "Wrote Resources/AppIcon.icns, docs/icon.png and docs/icon-1024.png"
