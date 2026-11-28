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

# AppIcon aus dem Asset-Katalog kompilieren (Assets.car + AppIcon.icns).
xcrun actool config/Assets.xcassets \
    --compile "$APP/Contents/Resources" \
    --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist build/actool-info.plist \
    --output-format human-readable-text --notices --warnings

# Modell mitliefern, falls vorhanden.
if ls Models/*.mlpackage >/dev/null 2>&1; then
    cp -R Models/*.mlpackage "$APP/Contents/Resources/"
fi

# Ohne SIGN_IDENTITY ein vorhandenes Apple-Development-Zertifikat nehmen. Ad-hoc-Signaturen
# ändern sich mit jedem Build, und macOS verwirft dann die Bildschirmaufnahme-Freigabe.
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning \
        | awk '/Apple Development/ {print $2; exit}')"   # SHA-1, da Namen doppelt sein können
    SIGN_IDENTITY="${SIGN_IDENTITY:--}"
fi

if [ "$SIGN_IDENTITY" = "-" ]; then
    echo "Warnung: ad-hoc signiert – Bildschirmaufnahme-Freigabe geht nach jedem Build verloren." >&2
    codesign --force --sign - "$APP"
else
    # Hardened Runtime + Zeitstempel: Voraussetzung für spätere Notarisierung.
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
echo "Fertig: $(pwd)/$APP"
