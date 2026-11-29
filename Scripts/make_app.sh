#!/bin/bash
#
# @Author: Danson zheng
# @Date: 2026-11-29
# @Description: MacClean.app 打包脚本 —— 把 SwiftPM 构建产物组装成标准 .app bundle。
#               用法：./Scripts/make_app.sh [release|debug]（默认 release）
#               产物：dist/MacClean.app；可选 ad-hoc 签名便于本机运行。
#

set -euo pipefail

CONFIGURATION="${1:-release}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_NAME="MacClean"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"

echo "🚀 [打包] 开始构建（${CONFIGURATION}）…"
cd "$ROOT_DIR"
swift build -c "$CONFIGURATION" --product MacCleanApp

BINARY_PATH="$(swift build -c "$CONFIGURATION" --product MacCleanApp --show-bin-path)/MacCleanApp"
echo "🚀 [打包] 二进制：$BINARY_PATH"

# 组装 bundle 结构
echo "🚀 [打包] 组装 $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BINARY_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# 拷贝应用图标（assets/AppIcon.icns，源图 assets/AppIcon-Source.png）
if [ -f "$ROOT_DIR/assets/AppIcon.icns" ]; then
    cp "$ROOT_DIR/assets/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
    echo "🚀 [打包] 应用图标已装入"
else
    echo "⚠️  [打包] 缺少 assets/AppIcon.icns，图标跳过"
fi

# 写 Info.plist（应用身份信息）
cat > "$APP_BUNDLE/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>MacClean</string>
    <key>CFBundleDisplayName</key>
    <string>MacClean</string>
    <key>CFBundleIdentifier</key>
    <string>com.danson.macclean</string>
    <key>CFBundleExecutable</key>
    <string>MacClean</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
</dict>
</plist>
PLIST

# ad-hoc 签名（本机可运行；正式分发需 Developer ID 签名 + 公证）
codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null && echo "🚀 [打包] ad-hoc 签名完成" || echo "⚠️  [打包] ad-hoc 签名跳过"

echo "✅ [打包] 完成：$APP_BUNDLE"
echo "   运行：open $APP_BUNDLE"
