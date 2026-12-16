#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
destination="$HOME/Applications/Camera Desk.app"
if pgrep -x CameraDesk >/dev/null; then
  echo "Quit Camera Desk before installing an update." >&2
  exit 1
fi
swift build --configuration release
binary_dir="$(swift build --configuration release --show-bin-path)"
staged="$(mktemp -d)"
trap 'rm -rf "$staged"' EXIT
app="$staged/Camera Desk.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$HOME/Applications"
install -m 755 "$binary_dir/CameraDesk" "$app/Contents/MacOS/CameraDesk"
cp scripts/Info.plist "$app/Contents/Info.plist"
scripts/make-icns.sh docs/assets/app-icon.png "$app/Contents/Resources/CameraDesk.icns"
codesign --force --sign "${CAMERA_DESK_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
ditto "$app" "$destination"
codesign --verify --strict "$destination"
printf '%s\n' "$destination"
