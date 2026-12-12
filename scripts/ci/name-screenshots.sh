#!/bin/bash
# Renames exported xcresult attachments (UUID file names) to their attachment names, e.g. 01-Home.png.
# Names are sanitized (characters invalid on NTFS/artifact upload become "_") and never overwrite each other.
set -euo pipefail
dir="${1:?usage: name-screenshots.sh <export-dir>}"
[ -f "$dir/manifest.json" ] || { echo "no manifest.json in $dir"; exit 0; }
jq -r '.[].attachments[] | "\(.exportedFileName)\t\(.suggestedHumanReadableName)"' "$dir/manifest.json" |
while IFS=$'\t' read -r file name; do
  # strip the "_<index>_<UUID>" suffix Xcode appends
  clean=$(printf '%s' "$name" | sed -E 's/_[0-9]+_[0-9A-Fa-f-]{36}(\.[A-Za-z0-9]+)$/\1/' | tr '"<>:|*?\\/\r\n' '_')
  [ -n "$clean" ] || clean="$file"
  target="$clean"
  if [ "$target" != "$file" ]; then
    base="${clean%.*}"; ext=""
    [ "$base" != "$clean" ] && ext=".${clean##*.}"
    n=1
    while [ -e "$dir/$target" ]; do target="${base}-${n}${ext}"; n=$((n+1)); done
    mv "$dir/$file" "$dir/$target"
  fi
done
ls -la "$dir"
