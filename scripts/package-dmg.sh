#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${1:-v1.0.0}"
APP_DIR="$ROOT_DIR/dist/SkyLoop.app"
if [ ! -d "$APP_DIR" ]; then
    echo "找不到 $APP_DIR，請先執行 ./scripts/build-app.sh" >&2
    exit 1
fi

STAGE_DIR="$(mktemp -d /tmp/skyloop-dmg.XXXXXX)"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -R "$APP_DIR" "$STAGE_DIR/SkyLoop.app"
ln -s /Applications "$STAGE_DIR/Applications"

DMG_OUT="$ROOT_DIR/dist/SkyLoop-${VERSION}.dmg"
ZIP_OUT="$ROOT_DIR/dist/SkyLoop-${VERSION}.zip"
rm -f "$DMG_OUT" "$ZIP_OUT"

echo "==> 打包 DMG: $DMG_OUT"
hdiutil create \
    -volname "SkyLoop" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_OUT"

echo "==> 打包 ZIP: $ZIP_OUT"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_OUT"

(cd "$ROOT_DIR/dist" && shasum -a 256 "SkyLoop-${VERSION}.dmg" "SkyLoop-${VERSION}.zip" > SHA256SUMS.txt)

echo "==> 打包完成："
ls -lh "$DMG_OUT" "$ZIP_OUT" "$ROOT_DIR/dist/SHA256SUMS.txt"
