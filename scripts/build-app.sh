#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

BUILD_ARGS=(-c release)
if [[ -n "${SWIFT_BUILD_EXTRA_ARGS:-}" ]]; then
  read -r -a EXTRA_ARGS <<< "$SWIFT_BUILD_EXTRA_ARGS"
  BUILD_ARGS+=("${EXTRA_ARGS[@]}")
fi

swift build "${BUILD_ARGS[@]}"

BIN_PATH="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/BusTracker51B"
APP_DIR="$ROOT_DIR/dist/51B Tracker.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"
cp "$BIN_PATH" "$MACOS_DIR/BusTracker51B"
chmod +x "$MACOS_DIR/BusTracker51B"

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>51B Tracker</string>
    <key>CFBundleDisplayName</key>
    <string>51B Tracker</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.BusTracker51B</string>
    <key>CFBundleExecutable</key>
    <string>BusTracker51B</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_DIR"
echo "Built $APP_DIR"
