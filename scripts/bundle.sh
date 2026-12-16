#!/bin/bash
# Builds Kestrel.app into ./build. Usage: scripts/bundle.sh [debug|release]
#
# Signing: ad-hoc by default. macOS ties the Screen Recording / Accessibility / Microphone
# permissions of an ad-hoc signed app to the exact build, so they must be granted again
# after every rebuild. Set KESTREL_SIGN_IDENTITY to a code-signing identity from your
# keychain (see: security find-identity -v -p codesigning) to keep them across rebuilds.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
swift build -c "$CONFIG" --product Kestrel
swift build -c "$CONFIG" --product kestrel-cli
BIN="$(swift build -c "$CONFIG" --show-bin-path)"
APP="build/Kestrel.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Kestrel" "$APP/Contents/MacOS/Kestrel"
cp "$BIN/kestrel-cli" "build/kestrel-cli"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.kestrel.app</string>
    <key>CFBundleName</key><string>Kestrel</string>
    <key>CFBundleDisplayName</key><string>Kestrel</string>
    <key>CFBundleExecutable</key><string>Kestrel</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>Kestrel listens so you can tell it what to do with your voice. Speech is recognised on this Mac.</string>
    <key>NSSpeechRecognitionUsageDescription</key><string>Kestrel turns what you say into text on this Mac.</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <!-- Model services on the local network are often plain http. -->
        <key>NSAllowsArbitraryLoads</key><true/>
    </dict>
</dict>
</plist>
PLIST
codesign --force --sign "${KESTREL_SIGN_IDENTITY:--}" --identifier local.kestrel.app "$APP"
echo "Built $APP ($CONFIG), signed with: ${KESTREL_SIGN_IDENTITY:-ad-hoc}"
