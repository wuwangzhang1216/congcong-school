#!/bin/bash
# Verify the same Swift decoding, field addressing and prompt keys used by the phone.
set -euo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
app="$root/apps/mobile/ChinaTextbookStudy"
out="$root/dist/ios-audio17"
swiftc -O -enable-bare-slash-regex "$app/Models/CoreTypes.swift" \
   "$app"/Domain/{LessonPreview,LessonSessionCompatibility,CampusScene,StudyCoach,SRS,StudyPlan}.swift \
   "$app/Services/SchoolNarration.swift" "$root/scripts/tts/ios17/CheckVoices.swift" -o "$out/check-narration"
cd "$out"
./check-narration "$app/Resources/SchoolVoices" "$@"
