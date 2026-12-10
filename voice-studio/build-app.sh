#!/bin/bash
# Builds Voice Studio.app, then VoiceStudio.dmg, VoiceStudio.zip and latest.json.
# Universal (Apple Silicon + Intel) when Xcode is installed; native architecture otherwise. Ad-hoc signed; no admin rights needed.
set -euo pipefail
cd "$(dirname "$0")"

BUILD="${BUILD_NUMBER:-1}"
VERSION="1.${BUILD}"
REPO="TheCrashWizrd8/All-Claude-Projects-Realeased-Here"

rm -rf build VoiceStudio.dmg VoiceStudio.zip latest.json
echo "Building…"
if xcodebuild -version >/dev/null 2>&1; then ARCHS=(--arch arm64 --arch x86_64); else ARCHS=(); fi
swift build -c release --product VoiceStudio ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

APP="build/dmg/Voice Studio.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/VoiceStudio" "$APP/Contents/MacOS/VoiceStudio"
cp web/index.html "$APP/Contents/Resources/index.html"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.voicestudio.app</string>
  <key>CFBundleName</key><string>Voice Studio</string>
  <key>CFBundleDisplayName</key><string>Voice Studio</string>
  <key>CFBundleExecutable</key><string>VoiceStudio</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Voice Studio listens to your microphone to clean up the audio, tell voices apart and caption them.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Voice Studio uses speech recognition to show live captions of what is said.</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "warning: ad-hoc signing failed"

echo "Packaging…"
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Voice Studio" -srcfolder build/dmg -ov -format UDZO VoiceStudio.dmg >/dev/null
ditto -c -k --keepParent "$APP" VoiceStudio.zip
NOTES="$(git log -1 --format=%s 2>/dev/null | sed 's/"/\\"/g' || true)"
cat > latest.json <<JSON
{"build": ${BUILD}, "version": "${VERSION}", "notes": "${NOTES}",
 "zip": "https://github.com/${REPO}/releases/download/voice-studio-latest/VoiceStudio.zip"}
JSON
echo "Done: $PWD/VoiceStudio.dmg"
