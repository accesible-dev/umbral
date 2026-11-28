#!/bin/bash
# Notariza y grapa el DMG. Requiere una cuenta de Apple Developer y:
#   APPLE_ID, APPLE_TEAM_ID, APPLE_APP_PASSWORD (contraseña específica de app)
# El DMG debe contener una app firmada con SIGN_IDENTITY (Developer ID).
set -euo pipefail
DMG="$1"
: "${APPLE_ID:?Falta APPLE_ID}"
: "${APPLE_TEAM_ID:?Falta APPLE_TEAM_ID}"
: "${APPLE_APP_PASSWORD:?Falta APPLE_APP_PASSWORD}"
xcrun notarytool submit "$DMG" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" \
  --password "$APPLE_APP_PASSWORD" --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
echo "Notarización completada"
