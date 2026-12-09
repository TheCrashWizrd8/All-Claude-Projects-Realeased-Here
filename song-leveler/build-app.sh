#!/bin/bash
# Builds Song Leveler.app (leveler + failover watchdog in one bundle), then SongLeveler.dmg, SongLeveler.zip and latest.json.
# Universal (Apple Silicon + Intel) when Xcode is installed; native architecture otherwise. Ad-hoc signed; no admin rights needed.
set -euo pipefail
cd "$(dirname "$0")"

BUILD="${BUILD_NUMBER:-1}"
VERSION="1.${BUILD}"
REPO="TheCrashWizrd8/All-Claude-Projects-Realeased-Here"

rm -rf build SongLeveler.dmg SongLeveler.zip SongLevelerProbes.zip latest.json
echo "Building…"
if xcodebuild -version >/dev/null 2>&1; then
  ARCHS=(--arch arm64 --arch x86_64)
else
  echo "Xcode not found: building for this Mac's architecture only."
  ARCHS=()
fi
swift build -c release --product SongLeveler ${ARCHS[@]+"${ARCHS[@]}"}
swift build -c release --product SongLevelerWatchdog ${ARCHS[@]+"${ARCHS[@]}"}
for probe in RouteProbe UsbProbe TapProbe; do swift build -c release --product $probe ${ARCHS[@]+"${ARCHS[@]}"}; done
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

APP="build/dmg/Song Leveler.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/SongLeveler" "$APP/Contents/MacOS/SongLeveler"
cp "$BIN/SongLevelerWatchdog" "$APP/Contents/MacOS/SongLevelerWatchdog"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.songleveler.app</string>
  <key>CFBundleName</key><string>Song Leveler</string>
  <key>CFBundleDisplayName</key><string>Song Leveler</string>
  <key>CFBundleExecutable</key><string>SongLeveler</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Song Leveler reads ProPresenter's audio from the virtual audio device so it can level it.</string>
  <key>NSAudioCaptureUsageDescription</key><string>Song Leveler copies ProPresenter's audio so it can level it. ProPresenter keeps playing normally.</string>
  <key>NSLocalNetworkUsageDescription</key><string>The failover watchdog talks to the M32 mixer, and Song Leveler talks to ProPresenter, over your local network.</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "warning: ad-hoc signing failed"

# Feasibility probes (docs/spike.md): ad-hoc signed command-line tools in one zip
mkdir -p build/probes/SongLevelerProbes
for probe in RouteProbe UsbProbe TapProbe; do cp "$BIN/$probe" build/probes/SongLevelerProbes/; codesign --force --sign - "build/probes/SongLevelerProbes/$probe" >/dev/null 2>&1 || true; done
cp docs/spike.md build/probes/SongLevelerProbes/README.md
(cd build/probes && ditto -c -k --norsrc --noextattr --noacl --keepParent SongLevelerProbes ../../SongLevelerProbes.zip)

echo "Packaging…"
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Song Leveler" -srcfolder build/dmg -ov -format UDZO SongLeveler.dmg >/dev/null
# For the in-app updater: the app as a zip, plus a small description of this build.
ditto -c -k --keepParent "$APP" SongLeveler.zip
NOTES="$(git log -1 --format=%s 2>/dev/null | sed 's/"/\\"/g' || true)"
cat > latest.json <<JSON
{"build": ${BUILD}, "version": "${VERSION}", "notes": "${NOTES}",
 "zip": "https://github.com/${REPO}/releases/download/song-leveler-latest/SongLeveler.zip"}
JSON
echo "Done: $PWD/SongLeveler.dmg"
