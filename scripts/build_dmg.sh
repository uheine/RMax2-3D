#!/bin/bash
# Baut eine mit Developer ID signierte DMG nach build/ (für GitHub-Releases).
# Notarisieren optional: NOTARY_PROFILE=<Name aus `xcrun notarytool store-credentials`>.
set -euo pipefail
cd "$(dirname "$0")/.."

ID="$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')"
[ -n "$ID" ] || { echo "Kein Developer-ID-Application-Zertifikat gefunden." >&2; exit 1; }
SIGN_IDENTITY="$ID" ./scripts/build_app.sh

VERSION="$(awk '$1 == "MARKETING_VERSION:" {gsub(/"/, "", $2); print $2}' project.yml)"
DMG="build/Rokid3DView-$VERSION.dmg"
STAGE="build/dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R build/Rokid3DView.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Rokid 3D View" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
codesign --force --timestamp --sign "$ID" "$DMG"
rm -rf "$STAGE"

if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
fi
echo "Fertig: $(pwd)/$DMG"
