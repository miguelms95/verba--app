#!/bin/bash
# Builds the app and packages it as build/Verba-<version>.dmg.
# With a Developer ID certificate the app and the dmg are notarized; save the login once with
#   xcrun notarytool store-credentials verba --apple-id <id> --team-id <team>
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${VERBA_NOTARY_PROFILE:-verba}"
IDENTITY=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ && !found {print $2; found=1}')

if [ -n "$IDENTITY" ]; then
  VERBA_SIGN_IDENTITY="$IDENTITY" VERBA_TIMESTAMP=--timestamp scripts/build.sh
else
  echo "No Developer ID certificate: the dmg will not be notarized."
  scripts/build.sh
fi
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
DMG="build/Verba-$VERSION.dmg"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

notarize() {
  local result
  result=$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1)
  echo "$result"
  grep -q "status: Accepted" <<<"$result"
}

# The app gets its own ticket so it opens offline once copied out of the dmg.
if [ -n "$IDENTITY" ]; then
  ditto -c -k --keepParent build/Verba.app "$STAGE/Verba.zip"
  notarize "$STAGE/Verba.zip"
  xcrun stapler staple build/Verba.app
  rm "$STAGE/Verba.zip"
fi

cp -R build/Verba.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -ov -volname Verba -srcfolder "$STAGE" -format UDZO "$DMG"

if [ -n "$IDENTITY" ]; then
  codesign --sign "$IDENTITY" --timestamp "$DMG"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
fi
echo "Built $DMG"
