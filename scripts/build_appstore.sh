#!/bin/bash
# Baut ein signiertes Installationspaket für den Mac App Store nach build/appstore/.
# Voraussetzungen: xcodegen, in Xcode angemeldeter Apple-Account, Modell in Models/.
# Optional: BUILD_NUMBER (Standard: Zeitstempel), TEAM_ID (Standard: aus dem Distribution-Zertifikat).
# Hochladen danach mit der App „Transporter“ oder: xcrun altool --upload-package …
set -euo pipefail
cd "$(dirname "$0")/.."

ls Models/*.mlpackage >/dev/null 2>&1 || { echo "Kein Modell in Models/ – erst scripts/download_model.sh ausführen." >&2; exit 1; }

TEAM_ID="${TEAM_ID:-$(security find-identity -v -p codesigning \
    | sed -n 's/.*"Apple Distribution: .*(\([A-Z0-9]\{10\}\))".*/\1/p' | head -1)}"
[ -n "$TEAM_ID" ] || { echo "Kein Apple-Distribution-Zertifikat gefunden; TEAM_ID setzen." >&2; exit 1; }
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

OUT=build/appstore
ARCHIVE="$OUT/Rokid3DView.xcarchive"
rm -rf "$OUT"
mkdir -p "$OUT"

xcodegen generate --quiet

xcodebuild archive \
    -project Rokid3DView.xcodeproj -scheme Rokid3DView -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$TEAM_ID" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" -quiet

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>destination</key><string>export</string>
	<key>teamID</key><string>$TEAM_ID</string>
	<key>signingStyle</key><string>automatic</string>
</dict>
</plist>
PLIST

xcodebuild -exportArchive -quiet -archivePath "$ARCHIVE" -exportPath "$OUT" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates

echo "Fertig: $(pwd)/$OUT/Rokid3DView.pkg (Build $BUILD_NUMBER)"
