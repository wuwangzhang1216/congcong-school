#!/usr/bin/env bash
# Build each book from its complete reference graph. Output must be a fresh directory.
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 scripts/ios_resources.py "$@"
