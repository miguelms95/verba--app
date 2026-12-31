#!/bin/bash
# Builds build/Verba.app
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f vendor/models/en-es-it-pt.tzf ] && [ -d vendor/tinyasr ] || scripts/fetch-deps.sh

MACOSX_DEPLOYMENT_TARGET=14.0 cargo build --quiet --release --features c-api --manifest-path vendor/tinyasr/Cargo.toml
swift build -c release

APP=build/Verba.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Models"
cp .build/release/Verba "$APP/Contents/MacOS/Verba"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp vendor/models/* "$APP/Contents/Resources/Models/"
cp vendor/tinyasr/LICENSE "$APP/Contents/Resources/TinyASR-LICENSE.txt"
cp Resources/THIRD-PARTY-NOTICES.txt "$APP/Contents/Resources/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

if [ ! -f build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable signature keeps the Microphone/Accessibility grants across rebuilds.
# Developer ID is preferred (needed to notarize), then Apple Development.
find_identity() { security find-identity -v -p codesigning | awk -v kind="$1" '$0 ~ kind {print $2}'; }
signed=
for identity in ${VERBA_SIGN_IDENTITY:-$(find_identity "Developer ID Application") $(find_identity "Apple Development")}; do
  if codesign --force --sign "$identity" --options runtime --entitlements Resources/Verba.entitlements \
      "${VERBA_TIMESTAMP:---timestamp=none}" "$APP" 2>/dev/null; then signed=1; break; fi
done
if [ -z "$signed" ]; then
  echo "No usable signing identity: signing ad hoc (permissions must be granted again after each build)."
  codesign --force --sign - "$APP"
fi
echo "Built $APP"
