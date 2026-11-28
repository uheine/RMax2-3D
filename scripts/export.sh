#!/bin/bash
# Archiviert das Xcode-Projekt und exportiert es.
#   scripts/export.sh appstore   → build/appstore/Rokid SBS 3D Viewer.pkg (für Transporter)
#   scripts/export.sh dmg        → build/RokidSBS3DViewer-<Version>.dmg (Developer ID, für GitHub)
# Optional: BUILD_NUMBER (Standard: Zeitstempel), NOTARY_PROFILE (nur dmg: notarisiert die DMG).
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-}"
case "$MODE" in
    appstore) METHOD=app-store-connect ;;
    dmg) METHOD=developer-id ;;
    *) echo "Aufruf: $0 appstore|dmg" >&2; exit 2 ;;
esac
ls Models/*.mlpackage >/dev/null 2>&1 || { echo "Kein Modell in Models/ – erst scripts/download_model.sh ausführen." >&2; exit 1; }

BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
OUT="build/$MODE"
ARCHIVE="$OUT/RokidSBS3DViewer.xcarchive"
rm -rf "$OUT"
mkdir -p "$OUT"

xcodebuild archive -quiet \
    -project RokidSBS3DViewer.xcodeproj -scheme RokidSBS3DViewer -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>$METHOD</string>
	<key>destination</key><string>export</string>
	<key>signingStyle</key><string>automatic</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -quiet -archivePath "$ARCHIVE" -exportPath "$OUT" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates

if [ "$MODE" = appstore ]; then
    echo "Fertig: $(pwd)/$OUT/Rokid SBS 3D Viewer.pkg (Build $BUILD_NUMBER)"
    exit 0
fi

APP="$OUT/Rokid SBS 3D Viewer.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/RokidSBS3DViewer-$VERSION.dmg"
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "Rokid SBS 3D Viewer" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
ID="$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')"
codesign --force --timestamp --sign "$ID" "$DMG"
if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
fi
echo "Fertig: $(pwd)/$DMG (Build $BUILD_NUMBER)"
