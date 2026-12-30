#!/bin/bash
# 编译并打包 Tesla 远程控制.app（macOS）
# 产物：build/Tesla 远程控制.app
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build"
APP="$OUT/Tesla 远程控制.app"
EXE="TeslaRemote"

decode_b64() { # $1=b64文件 $2=输出文件
  (base64 -D < "$1" > "$2" 2>/dev/null) || (base64 -d < "$1" > "$2")
}

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/app"

# 1) 车机端二进制：仓库以 deploy/carview.gz.b64（gzip+base64）存放，缺少 deploy/carview 时自动还原
if [ ! -f "$ROOT/deploy/carview" ] && [ -f "$ROOT/deploy/carview.gz.b64" ]; then
  (base64 -D < "$ROOT/deploy/carview.gz.b64" 2>/dev/null || base64 -d < "$ROOT/deploy/carview.gz.b64") | gzip -dc > "$ROOT/deploy/carview"
  chmod 755 "$ROOT/deploy/carview"
fi

# 2) 应用图标：优先用 assets/icon.icns，否则由 assets/icon256.png.b64 生成
ICON="$ROOT/assets/icon.icns"
if [ ! -f "$ICON" ] && [ -f "$ROOT/assets/icon256.png.b64" ]; then
  mkdir -p "$OUT/icon"
  decode_b64 "$ROOT/assets/icon256.png.b64" "$OUT/icon/icon_256x256.png"
  ICONSET="$OUT/icon/AppIcon.iconset"
  mkdir -p "$ICONSET"
  cp "$OUT/icon/icon_256x256.png" "$ICONSET/icon_256x256.png"
  for s in 16 32 128 512; do
    sips -z $s $s "$OUT/icon/icon_256x256.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null 2>&1 || true
  done
  cp "$OUT/icon/icon_256x256.png" "$ICONSET/icon_256x256@2x.png"
  cp "$OUT/icon/icon_256x256.png" "$ICONSET/icon_128x128@2x.png"
  iconutil -c icns "$ICONSET" -o "$OUT/icon/AppIcon.icns"
  ICON="$OUT/icon/AppIcon.icns"
fi

# 3) 编译 Swift 原生界面
swiftc -swift-version 5 -O -framework Cocoa "$ROOT/app/main.swift" -o "$APP/Contents/MacOS/$EXE"
chmod +x "$APP/Contents/MacOS/$EXE"

# 4) 装配 App bundle
cp "$ROOT/assets/Info.plist" "$APP/Contents/Info.plist"
[ -f "$ICON" ] && cp "$ICON" "$APP/Contents/Resources/icon.icns"
cp "$ROOT/app/server.py" "$ROOT/app/index.html" "$APP/Contents/Resources/app/"
mkdir -p "$APP/Contents/Resources/app/deploy"
for f in carview carview-run.sh carwake.sh; do
  cp "$ROOT/deploy/$f" "$APP/Contents/Resources/app/deploy/"
done
chmod 755 "$APP/Contents/Resources/app/deploy/carview" \
          "$APP/Contents/Resources/app/deploy/carview-run.sh" \
          "$APP/Contents/Resources/app/deploy/carwake.sh"

# 5) ad-hoc 签名
codesign --force --deep --sign - "$APP"

echo "已生成：$APP"
echo "安装：cp -R \"$APP\" /Applications/"
echo "若被 Gatekeeper 拦截：xattr -dr com.apple.quarantine \"/Applications/Tesla 远程控制.app\""
