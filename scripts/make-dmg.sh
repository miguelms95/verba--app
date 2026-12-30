#!/bin/bash
# Builds the app and packages it as build/Verba-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build.sh
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
DMG="build/Verba-$VERSION.dmg"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R build/Verba.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -ov -volname Verba -srcfolder "$STAGE" -format UDZO "$DMG"
echo "Built $DMG"
