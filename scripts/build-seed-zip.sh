#!/usr/bin/env bash
# Embed both starter books with full audio. A legacy second argument (lesson ID) is ignored.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# == 2 && "$2" == "$1"-u* ]]; then set -- "$1"; fi
if [[ ! -f "${IOS_ASSETS_OUT:-/tmp/release-assets-ios}/ios-manifest.json" ]]; then
  bash scripts/package-release-ios.sh "${1:-g1up}" "${2:-g1up-2026}"
fi
exec python3 scripts/ios_resources.py --seed apps/mobile/ChinaTextbookStudy/Resources/seed-data.zip "$@"
