#!/bin/bash
# Compile the actual iOS domain sources. No running simulator or device required.
set -euo pipefail
cd "$(dirname "$0")"
root=$(cd ../../.. && pwd)
app="$root/apps/mobile/ChinaTextbookStudy"
out="$root/dist/ios-audio17"
python3 -B prepare_input.py "$@"
swiftc -enable-bare-slash-regex "$app/Models/CoreTypes.swift" \
    "$app"/Domain/{LessonPreview,LessonSessionCompatibility,CampusScene,StudyCoach,SRS,StudyPlan}.swift \
    main.swift -o "$out/extract"
cd "$out"
./extract
