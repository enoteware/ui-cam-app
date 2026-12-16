#!/bin/bash
set -euo pipefail

source_png="$1"
output_icns="$2"
scratch="$(mktemp -d)"
trap 'rm -r "$scratch"' EXIT
iconset="$scratch/CameraDesk.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
  /usr/bin/sips -z "$size" "$size" "$source_png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  /usr/bin/sips -z "$double" "$double" "$source_png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$output_icns"
