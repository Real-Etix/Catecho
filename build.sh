#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
RADIO_OUTPUT_DIR="${1:-$RADIO_SOURCE_DIR/dist}"
# Keep the original executable and preference identifier for compatibility.
RADIO_APP="$RADIO_OUTPUT_DIR/Catecho.app"
mkdir -p "$RADIO_APP/Contents/MacOS" "$RADIO_APP/Contents/Resources"
swiftc "${RADIO_FLAGS[@]}" "${RADIO_LINK_FLAGS[@]}" -parse-as-library -O -whole-module-optimization "$RADIO_SOURCE_DIR"/Sources/Core/*.swift "$RADIO_SOURCE_DIR"/Sources/App/*.swift -o "$RADIO_APP/Contents/MacOS/LittleRadio" -framework AppKit -framework Vision -framework Carbon -framework SwiftUI -framework ServiceManagement -framework UserNotifications -Xlinker -weak_framework -Xlinker Translation
cp "$RADIO_SOURCE_DIR/Resources/Catecho.icns" "$RADIO_APP/Contents/Resources/Catecho.icns"
cp "$RADIO_SOURCE_DIR/Vendor/ZIPFoundation/LICENSE" "$RADIO_APP/Contents/Resources/ZIPFoundation-LICENSE.txt"
mkdir -p "$RADIO_APP/Contents/Resources/ZIPFoundation.bundle"
cp "$RADIO_SOURCE_DIR/Vendor/ZIPFoundation/Sources/ZIPFoundation/Resources/PrivacyInfo.xcprivacy" "$RADIO_APP/Contents/Resources/ZIPFoundation.bundle/PrivacyInfo.xcprivacy"
cp "$RADIO_SOURCE_DIR/Vendor/Zstd/LICENSE" "$RADIO_APP/Contents/Resources/Zstandard-LICENSE.txt"
rm -rf "$RADIO_APP/Contents/Resources/ReaderMedia"
mkdir -p "$RADIO_APP/Contents/Resources/ReaderMedia/vendor"
cp "$RADIO_SOURCE_DIR/setup-reader-media.sh" "$RADIO_APP/Contents/Resources/"
cp "$RADIO_SOURCE_DIR/ReaderMedia/worker.py" "$RADIO_SOURCE_DIR/ReaderMedia/bilibili_page.py" "$RADIO_SOURCE_DIR/ReaderMedia/requirements.txt" "$RADIO_SOURCE_DIR/ReaderMedia/setup_runtime.py" "$RADIO_APP/Contents/Resources/ReaderMedia/"
cp "$RADIO_SOURCE_DIR/ReaderMedia/UPSTREAM.md" "$RADIO_APP/Contents/Resources/ReaderMedia/"
cp "$RADIO_SOURCE_DIR/ReaderMedia/vendor/"*.py "$RADIO_SOURCE_DIR/ReaderMedia/vendor/LICENSE" "$RADIO_SOURCE_DIR/ReaderMedia/vendor/original-sha256.json" "$RADIO_APP/Contents/Resources/ReaderMedia/vendor/"
cat > "$RADIO_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>NSServices</key>
    <array><dict>
        <key>NSMenuItem</key><dict><key>default</key><string>Translate &amp; Explain with Catecho</string></dict>
        <key>NSMessage</key><string>translateSelection</string>
        <key>NSPortName</key><string>Catecho</string>
        <key>NSRequiredContext</key><dict/>
        <key>NSSendTypes</key><array><string>public.utf8-plain-text</string></array>
    </dict></array>
<key>CFBundleExecutable</key><string>LittleRadio</string>
<key>CFBundleIdentifier</key><string>local.littleradio.desktop</string>
<key>CFBundleName</key><string>Catecho</string>
<key>CFBundleDisplayName</key><string>Catecho</string>
<key>CFBundleIconFile</key><string>Catecho.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.15.0</string>
<key>CFBundleVersion</key><string>32</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string><string>zh-Hant</string></array>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>Catecho prototype</string>
</dict></plist>
PLIST
codesign --force --sign - "$RADIO_APP"
printf 'Built %s\n' "$RADIO_APP"
