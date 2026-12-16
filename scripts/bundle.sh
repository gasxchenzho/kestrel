#!/bin/bash
# Builds Kestrel.app into ./build. Usage: scripts/bundle.sh [debug|release]
#
# Signing: macOS ties the Screen Recording / Accessibility / Microphone permissions of an app
# to its signature. Signed ad hoc, that is the exact build: every rebuild loses them, and the
# switches in System Settings stay on without applying. So this script signs with a
# code-signing identity from your keychain when it finds one (any free Apple ID in Xcode gives
# you an "Apple Development" one), and falls back to ad hoc.
#   KESTREL_SIGN_IDENTITY="<name or hash>"   use this identity (security find-identity -v -p codesigning)
#   KESTREL_SIGN_IDENTITY=-                  sign ad hoc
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
IDENTITY="${KESTREL_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development|Developer ID Application/ {print $2; exit}')"
fi
if [ -n "$IDENTITY" ] && [ "$IDENTITY" != "-" ] && codesign --force --sign "$IDENTITY" --identifier local.kestrel.app "$APP" 2>/dev/null; then
  echo "Built $APP ($CONFIG), signed with a code-signing identity: permissions survive rebuilds."
else
  codesign --force --sign - --identifier local.kestrel.app "$APP"
  echo "Built $APP ($CONFIG), signed ad hoc: macOS asks for the permissions again after every rebuild."
fi
