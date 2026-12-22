#!/usr/bin/env bash
set -euo pipefail

# The native iOS icon is the opaque, close-up portrait in Assets.xcassets.
# Running without arguments verifies the committed icon and never replaces it.
project_root="$(cd "$(dirname "$0")/../.." && pwd)"
icon="$project_root/apps/mobile/ChinaTextbookStudy/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
if (( $# > 1 )); then
  echo "Usage: $0 [opaque-1024px-portrait.png]" >&2
  exit 2
fi
source_icon="${1:-$icon}"
properties="$(sips -g format -g pixelWidth -g pixelHeight -g hasAlpha "$source_icon")"
for expected in "format: png" "pixelWidth: 1024" "pixelHeight: 1024" "hasAlpha: no"; do
  grep -Eq "^[[:space:]]*$expected$" <<<"$properties" || {
    echo "Expected a 1024 x 1024 PNG with no alpha channel." >&2
    exit 1
  }
done
if [[ ! "$source_icon" -ef "$icon" ]]; then
  cp "$source_icon" "$icon"
fi
echo "Verified $icon"
