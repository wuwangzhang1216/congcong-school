#!/bin/bash
# Exercise the real URLSession downloader against locally staged immutable files.
set -euo pipefail
cd "$(dirname "$0")/../../.."
out="$PWD/dist/ondemand"
test -f "$out/assets/ios-manifest.json"
stage=$(mktemp -d)
device=
server=
cleanup() {
    if [[ -n "$server" ]]; then kill "$server" 2>/dev/null || true; fi
    if [[ -n "$device" ]]; then
        xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
        xcrun simctl delete "$device"
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
ln -s "$out/assets" "$stage/v1.9.7-ios-resources"
mkdir "$stage/v1.9.5-ios-resources" "$stage/v1.9.6-ios-resources"
ln -s "$PWD"/dist/ios-sync/v1.9.5-ios-resources/packs/audio-ios-*.zip "$stage/v1.9.5-ios-resources/"
ln -s "$PWD"/dist/release196/assets/audio-ios-*.zip "$stage/v1.9.6-ios-resources/"
python3 -u -m http.server 19277 --bind 127.0.0.1 --directory "$stage" >"$out/local-http.log" 2>&1 &
server=$!
device=$(xcrun simctl create '聪聪分包测试' com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro-Max)
kill -0 "$server"
echo "$device" > "$out/simulator.id"
xcrun simctl boot "$device"
cd apps/mobile
xcodegen generate
xcodebuild test -scheme ChinaTextbookStudy -project ChinaTextbookStudy.xcodeproj \
    -destination "platform=iOS Simulator,id=$device" -derivedDataPath build \
    -only-testing:ChinaTextbookStudyTests \
    -only-testing:ChinaTextbookStudyUITests/FirstRunJourneyUITests/testUndownloadedBookOffersOfflineWorkshop \
    -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
