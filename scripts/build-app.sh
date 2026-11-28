#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

# 優先使用 Command Line Tools，避免未同意完整 Xcode 授權時卡住
if [ -d "/Library/Developer/CommandLineTools" ]; then
    export DEVELOPER_DIR="/Library/Developer/CommandLineTools"
fi

echo "==> 1. 產生 AppIcon.icns"
ICONSET="$ROOT_DIR/Resources/AppIcon.iconset"
ICNS="$ROOT_DIR/Resources/AppIcon.icns"
mkdir -p "$ROOT_DIR/Resources"
swiftc -O -module-cache-path /tmp/skyloop_modcache "$ROOT_DIR/scripts/generate-icon.swift" -o /tmp/skyloop_gen_icon
/tmp/skyloop_gen_icon "$ICONSET"
iconutil -c icns "$ICONSET" -o "$ICNS"
rm -rf "$ICONSET" /tmp/skyloop_gen_icon

echo "==> 2. 編譯 SkyLoopApp 與 skyloop CLI (release)"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
APP_DIR="$ROOT_DIR/dist/SkyLoop.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Helpers" "$APP_DIR/Contents/Resources"

cp "$BIN_DIR/SkyLoopApp" "$APP_DIR/Contents/MacOS/SkyLoopApp"
cp "$BIN_DIR/skyloop" "$APP_DIR/Contents/Helpers/skyloop"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ICNS" "$APP_DIR/Contents/Resources/AppIcon.icns"
chmod +x "$APP_DIR/Contents/MacOS/SkyLoopApp" "$APP_DIR/Contents/Helpers/skyloop"

echo "==> 3. Ad-hoc 簽章"
codesign --force --deep --sign - "$APP_DIR"

echo "==> 完成！已產出：$APP_DIR"
echo "    CLI 位置：$APP_DIR/Contents/Helpers/skyloop"
