#!/bin/bash
# Compila Umbral y monta Umbral.app.
#
# Uso: scripts/build-app.sh [versión] [número de compilación]
# Variables opcionales:
#   UMBRAL_REPO        propietario/repositorio de GitHub (para buscar actualizaciones)
#   UMBRAL_SKIP_QEMU=1 no integrar QEMU (la app buscará QEMU de Homebrew)
#   SIGN_IDENTITY      identidad "Developer ID Application: …" (si no, firma ad hoc)
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
VERSION="${1:-0.1.0}"
BUILD="${2:-1}"
REPO="${UMBRAL_REPO:-OWNER/umbral}"
OUT="$ROOT/build"
APP="$OUT/Umbral.app"

echo "==> Comprobando las cadenas traducidas"
python3 tools/gen_strings.py --check

echo "==> Compilando (release, arm64)"
swift build -c release --arch arm64 --product Umbral
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Umbral"

echo "==> Montando $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/Umbral"

sed -e "s|__VERSION__|$VERSION|" -e "s|__BUILD__|$BUILD|" -e "s|__GITHUB_REPOSITORY__|$REPO|" \
    Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"

cp -R Resources/es.lproj Resources/en.lproj "$APP/Contents/Resources/"
cp docs/Ayuda.md "$APP/Contents/Resources/Ayuda.md"
cp docs/Help.md "$APP/Contents/Resources/Help.md"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"

echo "==> Icono"
ICONSET="$OUT/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
SRC="Resources/Icon/AppIcon-1024.png"
for size in 16 32 128 256 512; do
  sips -z $size $size "$SRC" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double "$SRC" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

if [ "${UMBRAL_SKIP_QEMU:-0}" != "1" ]; then
  echo "==> Integrando QEMU y swtpm"
  python3 scripts/bundle-qemu.py "$APP"
fi

echo "==> Firmando"
scripts/sign.sh "$APP"

echo "==> Listo: $APP"
