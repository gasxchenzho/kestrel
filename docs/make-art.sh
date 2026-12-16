#!/bin/bash
# Photographs the art pages in this folder with headless Chrome:
#   banner.png, social.png, features*.png, how*.png, bench.png and demo.gif (the GIF needs ffmpeg)
#   bash docs/make-art.sh          (CHROME=/path/to/chrome to use another browser)
set -euo pipefail
cd "$(dirname "$0")"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
shot() {  # url, output, width, height, scale
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 \
    --force-device-scale-factor="$5" --user-data-dir="$TMP/p-$RANDOM$RANDOM" --window-size="$3,$4" \
    --screenshot="$2" "$1" >/dev/null 2>&1
}
shot "file://$PWD/art-banner.html" "$PWD/banner.png" 1280 400 1.5
shot "file://$PWD/art-banner.html?social" "$PWD/social.png" 1280 640 1
shot "file://$PWD/art-features.html" "$PWD/features.png" 1040 406 2
shot "file://$PWD/art-features.html?zh" "$PWD/features.zh-CN.png" 1040 406 2
shot "file://$PWD/art-how.html" "$PWD/how.png" 1040 318 2
shot "file://$PWD/art-how.html?zh" "$PWD/how.zh-CN.png" 1040 318 2
shot "file://$PWD/art-bench.html" "$PWD/bench.png" 1040 412 2
# The demo: one picture every 1/10 s of its 12.4 s loop, six at a time.
FPS=10; FRAMES=124
for i in $(seq 0 $((FRAMES - 1))); do
  t=$(awk "BEGIN{printf \"%.2f\", $i/$FPS}")
  shot "file://$PWD/art-demo.html?t=$t" "$TMP/f$(printf %04d "$i").png" 1120 660 1 &
  if (( i % 6 == 5 )); then wait; fi
done
wait
# Chrome started six at a time now and then writes nothing: take those again, one by one.
for i in $(seq 0 $((FRAMES - 1))); do
  f="$TMP/f$(printf %04d "$i").png"
  for try in 1 2 3; do
    [ -s "$f" ] && break
    shot "file://$PWD/art-demo.html?t=$(awk "BEGIN{printf \"%.2f\", $i/$FPS}")" "$f" 1120 660 1
  done
  [ -s "$f" ] || { echo "frame $i could not be taken" >&2; exit 1; }
done
ffmpeg -loglevel error -y -framerate $FPS -i "$TMP/f%04d.png" \
  -vf "scale=900:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" \
  -loop 0 "$PWD/demo.gif"
ls -la banner.png bench.png demo.gif | awk '{print $5, $9}'
