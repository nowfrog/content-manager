#!/bin/bash
set -euo pipefail
latest=$(ls -d /Applications/Xcode_*.app 2>/dev/null | sort -V | tail -n 1 || true)
if [ -z "$latest" ]; then echo "No /Applications/Xcode_*.app found" >&2; exit 1; fi
sudo xcode-select -s "$latest/Contents/Developer"
ver=$(xcodebuild -version)
echo "$ver"
major=$(echo "$ver" | sed -nE "1s/^Xcode ([0-9]+).*/\1/p")
if [ "$major" -lt 26 ]; then echo "Xcode $major < 26" >&2; exit 1; fi
