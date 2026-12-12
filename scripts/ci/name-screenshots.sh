#!/bin/bash
# Renames exported xcresult attachments (UUID file names) to their attachment names, e.g. 01-Home.png.
set -euo pipefail
dir="${1:?usage: name-screenshots.sh <export-dir>}"
[ -f "$dir/manifest.json" ] || { echo "no manifest.json in $dir"; exit 0; }
jq -r '.[].attachments[] | "\(.exportedFileName)\t\(.suggestedHumanReadableName)"' "$dir/manifest.json" |
while IFS=$'\t' read -r file name; do
  # strip the "_<index>_<UUID>" suffix Xcode appends
  clean=$(echo "$name" | sed -E 's/_[0-9]+_[0-9A-Fa-f-]{36}(\.[A-Za-z0-9]+)$/\1/')
  mv "$dir/$file" "$dir/$clean"
done
ls -la "$dir"
