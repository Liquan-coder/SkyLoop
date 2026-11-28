#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

UNIVERSAL=false
for arg in "$@"; do
    if [ "$arg" = "--universal" ]; then
        UNIVERSAL=true
    fi
done

# 若系統有 Command Line Tools 且未設定 DEVELOPER_DIR（且無完整 Xcode 授權），優先用 CLT
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "/Library/Developer/CommandLineTools" ]; then
    if ! xcodebuild -version >/dev/null 2>&1; then
        export DEVELOPER_DIR="/Library/Developer/CommandLineTools"
    fi
fi

echo "==> 1. 準備 AppIcon.icns"
ICONSET="$ROOT_DIR/Resources/AppIcon.iconset"
ICNS="$ROOT_DIR/Resources/AppIcon.icns"
mkdir -p "$ROOT_DIR/Resources"
if [ ! -f "$ICNS" ]; then
    swiftc -O -module-cache-path /tmp/skyloop_modcache "$ROOT_DIR/scripts/generate-icon.swift" -o /tmp/skyloop_gen_icon
    /tmp/skyloop_gen_icon "$ICONSET"
    iconutil -c icns "$ICONSET" -o "$ICNS"
    rm -rf "$ICONSET" /tmp/skyloop_gen_icon
else
    echo "    使用既有 $ICNS"
fi

echo "==> 2. 編譯 SkyLoopApp 與 skyloop CLI (release, universal=$UNIVERSAL)"
if [ "$UNIVERSAL" = true ]; then
    swift build -c release --arch arm64 --arch x86_64
    BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
else
    swift build -c release
    BIN_DIR="$(swift build -c release --show-bin-path)"
fi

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
codesign --verify --deep --strict "$APP_DIR"

echo "==> 完成！已產出：$APP_DIR"
echo "    CLI 位置：$APP_DIR/Contents/Helpers/skyloop"
