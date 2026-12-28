#!/bin/bash
# Builds the SwiftUI desktop app and packages it as AnalizaKolarska.app with an icon.
# Usage: bash build.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/.build"
APP_BUNDLE="$BUILD_DIR/AnalizaKolarska.app"
EXEC_NAME="AK"

BUILD_ARGS=(-c release --package-path "$SCRIPT_DIR")
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
if [ -d "$SDK_PATH" ]; then
  BUILD_ARGS+=(--sdk "$SDK_PATH")
fi

echo "==> Budowanie biblioteki Rust (ak_core, release)…"
(cd rust && cargo build --release)

echo "==> Kopiowanie biblioteki Rust do Resources…"
mkdir -p Sources/AK/Resources
cp rust/target/release/libak_core.dylib Sources/AK/Resources/

echo "==> Budowanie pakietu Swift (release)…"
swift build "${BUILD_ARGS[@]}"

BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
EXEC_PATH="$BIN_DIR/$EXEC_NAME"
if [ ! -x "$EXEC_PATH" ]; then
  echo "Nie znaleziono pliku wykonywalnego '$EXEC_NAME' w $BIN_DIR" >&2
  exit 1
fi

mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$EXEC_PATH" "$APP_BUNDLE/Contents/MacOS/$EXEC_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$EXEC_NAME"

# Convert the repository icon into AppIcon.icns.
ICON_PNG="$SCRIPT_DIR/icon.png"
ICON_ICNS="$BUILD_DIR/AppIcon.icns"
if [ -f "$ICON_PNG" ] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  ICONSET="$BUILD_DIR/AppIcon.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ICON_PNG" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$ICON_PNG" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$ICON_ICNS"
  rm -rf "$ICONSET"
  cp "$ICON_ICNS" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
else
  echo "==> Uwaga: nie można utworzyć ikony (brak icon.png lub narzędzi sips/iconutil)." >&2
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Analiza Kolarska</string>
    <key>CFBundleDisplayName</key>
    <string>Analiza Kolarska</string>
    <key>CFBundleIdentifier</key>
    <string>pl.analizakolarska.desktop</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP_BUNDLE"
codesign --verify --strict "$APP_BUNDLE"
echo "==> Gotowe: $APP_BUNDLE"
