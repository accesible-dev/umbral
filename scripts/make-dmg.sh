#!/bin/bash
# Crea Umbral-<versión>.dmg con la aplicación, un acceso a /Applications
# y las instrucciones de instalación accesibles en texto plano.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-0.1.0}"
APP="build/Umbral.app"
STAGE="build/dmg"
DMG="build/Umbral-$VERSION.dmg"

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Aplicaciones"
cp docs/INSTALACION.md "$STAGE/LEEME - Instalacion.txt"

hdiutil create -volname "Umbral $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi
shasum -a 256 "$DMG" | tee "$DMG.sha256"
echo "DMG: $DMG"
