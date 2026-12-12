#!/usr/bin/env bash
# Build an unsigned IPA (SideStore re-signs on device). Usage: package-ipa.sh <outDir>
set -euo pipefail
OUT_DIR="${1:?usage: package-ipa.sh <outDir>}"
RUN_NUMBER="${RUN_NUMBER:-${GITHUB_RUN_NUMBER:-1}}"
BUNDLE_ID="com.nowfrog.contentmanager"
ARCHIVE=build/ContentManager.xcarchive

rm -rf build
xcodebuild archive -project ContentManager.xcodeproj -scheme ContentManager \
  -configuration Release -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  CURRENT_PROJECT_VERSION="$RUN_NUMBER"

APP="$ARCHIVE/Products/Applications/Content Manager.app"
[ -d "$APP" ] || { echo "error: $APP not found" >&2; exit 1; }

VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Info.plist")
mkdir -p build/ipa/Payload "$OUT_DIR"
OUT_DIR=$(cd "$OUT_DIR" && pwd)
rm -rf build/ipa/Payload/*
cp -R "$APP" build/ipa/Payload/
IPA="$OUT_DIR/ContentManager-$VERSION-$RUN_NUMBER.ipa"
rm -f "$IPA"
(cd build/ipa && zip -qry "$IPA" Payload)

SIZE=$(stat -f%z "$IPA" 2>/dev/null || stat -c%s "$IPA")
[ "$SIZE" -ge 102400 ] || { echo "error: IPA too small ($SIZE bytes)" >&2; exit 1; }
ID=$(plutil -extract CFBundleIdentifier raw "build/ipa/Payload/Content Manager.app/Info.plist")
[ "$ID" = "$BUNDLE_ID" ] || { echo "error: bundle id is $ID" >&2; exit 1; }
echo "Built $IPA ($SIZE bytes, $ID)"
