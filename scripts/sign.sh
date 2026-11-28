#!/bin/bash
# Firma Umbral.app.
#
# Sin SIGN_IDENTITY: firma ad hoc (sirve para probar; Gatekeeper pedirá
# permiso la primera vez). Con SIGN_IDENTITY="Developer ID Application: …":
# firma con entorno de ejecución reforzado, lista para notarizar.
set -euo pipefail
APP="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IDENTITY="${SIGN_IDENTITY:--}"
OPTS=(--force --timestamp=none)
if [ "$IDENTITY" != "-" ]; then
  OPTS=(--force --timestamp --options runtime)
fi

# 1. Bibliotecas
if [ -d "$APP/Contents/Frameworks" ]; then
  find "$APP/Contents/Frameworks" -type f \( -name "*.dylib" -o -perm -u+x \) -print0 |
    while IFS= read -r -d '' lib; do
      codesign "${OPTS[@]}" --sign "$IDENTITY" "$lib"
    done
fi

# 2. Herramientas auxiliares
for tool in qemu-img swtpm; do
  if [ -f "$APP/Contents/MacOS/$tool" ]; then
    codesign "${OPTS[@]}" --sign "$IDENTITY" "$APP/Contents/MacOS/$tool"
  fi
done

# 3. QEMU con el derecho de hipervisor (imprescindible para HVF)
if [ -f "$APP/Contents/MacOS/qemu-system-aarch64" ]; then
  codesign "${OPTS[@]}" --sign "$IDENTITY" \
    --entitlements "$ROOT/Resources/QEMU.entitlements" \
    "$APP/Contents/MacOS/qemu-system-aarch64"
fi

# 4. Aplicación
codesign "${OPTS[@]}" --sign "$IDENTITY" \
  --entitlements "$ROOT/Resources/Umbral.entitlements" \
  "$APP"

codesign --verify --deep --strict --verbose=2 "$APP"
echo "Firma correcta ($IDENTITY)"
