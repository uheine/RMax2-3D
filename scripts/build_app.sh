#!/bin/bash
# Baut Rokid3DView.app nach build/. Signatur: $SIGN_IDENTITY oder ad-hoc ("-").
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Rokid3DView"

APP="build/Rokid3DView.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Rokid3DView"
cp config/Info.plist "$APP/Contents/Info.plist"

# Modell mitliefern, falls vorhanden.
if ls Models/*.mlpackage >/dev/null 2>&1; then
    cp -R Models/*.mlpackage "$APP/Contents/Resources/"
fi

if [ "${SIGN_IDENTITY:--}" = "-" ]; then
    codesign --force --sign - "$APP"
else
    # Hardened Runtime + Zeitstempel: Voraussetzung für spätere Notarisierung.
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
echo "Fertig: $(pwd)/$APP"
