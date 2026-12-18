#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="SpotifyFriendsWidget"
APP_BUNDLE="${SCRIPT_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS}" "${RESOURCES}"

ARCH="$(uname -m)"
echo "Compiling ${APP_NAME} (${ARCH}, min macOS 13.0)..."
swiftc \
    -target "${ARCH}-apple-macos13.0" \
    -swift-version 5 \
    -O \
    -framework Cocoa \
    -framework SwiftUI \
    -framework Combine \
    -framework CryptoKit \
    -framework WebKit \
    -framework ServiceManagement \
    -framework UserNotifications \
    "${SCRIPT_DIR}/Sources/Models.swift" \
    "${SCRIPT_DIR}/Sources/TOTP.swift" \
    "${SCRIPT_DIR}/Sources/SpotifyService.swift" \
    "${SCRIPT_DIR}/Sources/SpotifyLoginWindow.swift" \
    "${SCRIPT_DIR}/Sources/WidgetView.swift" \
    "${SCRIPT_DIR}/Sources/CompanionPopoverView.swift" \
    "${SCRIPT_DIR}/Sources/SettingsView.swift" \
    "${SCRIPT_DIR}/Sources/UpdateChecker.swift" \
    "${SCRIPT_DIR}/Sources/AppDelegate.swift" \
    "${SCRIPT_DIR}/Sources/main.swift" \
    -o "${MACOS}/${APP_NAME}"

APP_VERSION="${APP_VERSION:-0.1.0}"

cat > "${CONTENTS}/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_TW</string>
    <key>CFBundleDisplayName</key>
    <string>Spotify 好友動態</string>
    <key>CFBundleExecutable</key>
    <string>SpotifyFriendsWidget</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.spotify-friends-widget</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SpotifyFriendsWidget</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>用於讀取及控制本機 Spotify 目前播放的歌曲。</string>
</dict>
</plist>
PLIST

PREBUILT_ICON="${SCRIPT_DIR}/Assets/AppIcon.icns"
if [[ -f "${PREBUILT_ICON}" ]]; then
    echo "Using prebuilt icon from Assets/AppIcon.icns..."
    cp "${PREBUILT_ICON}" "${RESOURCES}/AppIcon.icns"
elif python3 -c "import PIL" >/dev/null 2>&1; then
    echo "Generating app icon..."
    ICONSET="${SCRIPT_DIR}/AppIcon.iconset"
    rm -rf "${ICONSET}"
    mkdir -p "${ICONSET}"

    python3 - << PYEOF
from PIL import Image, ImageDraw
import os

out_dir = "${ICONSET}"
base = 1024
img = Image.new("RGBA", (base, base), (0, 0, 0, 0))
draw = ImageDraw.Draw(img)

pad = 64
radius = 220
draw.rounded_rectangle([pad, pad, base - pad, base - pad], radius=radius, fill=(18, 22, 20, 255))
draw.rounded_rectangle([pad, pad, base - pad, base - pad], radius=radius, outline=(29, 185, 84, 180), width=18)

cx, cy = base // 2, base // 2
draw.ellipse([cx - 290, cy - 290, cx + 290, cy + 290], fill=(29, 185, 84, 255))

bars = [(cx - 120, 160), (cx, 280), (cx + 120, 200)]
bar_w = 56
for bx, bh in bars:
    draw.rounded_rectangle([bx - bar_w // 2, cy - bh // 2, bx + bar_w // 2, cy + bh // 2], radius=28, fill=(18, 22, 20, 255))

for s in [16, 32, 128, 256, 512]:
    img.resize((s, s), Image.Resampling.LANCZOS).save(os.path.join(out_dir, f"icon_{s}x{s}.png"))
    img.resize((s * 2, s * 2), Image.Resampling.LANCZOS).save(os.path.join(out_dir, f"icon_{s}x{s}@2x.png"))
PYEOF

    if ! iconutil -c icns "${ICONSET}" -o "${RESOURCES}/AppIcon.icns"; then
        echo "Warning: iconutil failed, continuing without custom icon."
    fi
    rm -rf "${ICONSET}"
else
    echo "Skipping app icon (Pillow not installed and Assets/AppIcon.icns not found)."
fi

codesign --force --deep --sign - "${APP_BUNDLE}" 2>/dev/null || true
echo "Build complete: ${APP_BUNDLE}"
