#!/usr/bin/env bash
set -euo pipefail

# With no arguments, verify the primary icon and every alternate without writing.
project_root="$(cd "$(dirname "$0")/../.." && pwd)"
mobile="$project_root/apps/mobile"
assets="$mobile/ChinaTextbookStudy/Resources/Assets.xcassets"
icon="$assets/AppIcon.appiconset/icon-1024.png"
if (( $# > 1 )); then
  echo "Usage: $0 [opaque-1024px-portrait.png]" >&2
  exit 2
fi

verify_icon() {
  local properties expected
  properties="$(sips -g format -g pixelWidth -g pixelHeight -g hasAlpha "$1")"
  for expected in "format: png" "pixelWidth: 1024" "pixelHeight: 1024" "hasAlpha: no"; do
    grep -Eq "^[[:space:]]*$expected$" <<<"$properties" || {
      echo "Expected a 1024 x 1024 PNG with no alpha channel at $1" >&2
      exit 1
    }
  done
  echo "Verified $1"
}

if (( $# == 1 )); then
  verify_icon "$1"
  if [[ ! "$1" -ef "$icon" ]]; then
    cp "$1" "$icon"
  fi
  sips -Z 384 -s format jpeg -s formatOptions 92 "$icon" \
    --out "$mobile/Shared/MoodArt.xcassets/MoodHappy.imageset/MoodHappy.jpg" >/dev/null
else
  verify_icon "$icon"
  for mood in Excited Proud Tired Longing Pout Sad Sleeping; do
    verify_icon "$assets/AppIcon$mood.appiconset/icon-1024.png"
  done
fi
