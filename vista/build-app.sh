#!/bin/bash
# Builds Vista.app, then Vista.dmg, Vista.zip and latest.json.
# Universal (Apple Silicon + Intel) when Xcode is installed; native architecture otherwise. Ad-hoc signed; no admin rights needed.
#
# NDI: set NDI_DYLIB to the libndi.dylib from the NDI SDK (the CI workflow downloads it). It is copied into
# Contents/Frameworks unchanged; it is already signed by its publisher, so it is NOT re-signed here.
set -euo pipefail
cd "$(dirname "$0")"

BUILD="${BUILD_NUMBER:-1}"
VERSION="1.${BUILD}"
REPO="TheCrashWizrd8/All-Claude-Projects-Realeased-Here"

rm -rf build Vista.dmg Vista.zip latest.json
echo "Building…"
if xcodebuild -version >/dev/null 2>&1; then
  ARCHS=(--arch arm64 --arch x86_64)
else
  echo "Xcode not found: building for this Mac's architecture only."
  ARCHS=()
fi
swift build -c release --product Vista ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

APP="build/dmg/Vista.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/Vista" "$APP/Contents/MacOS/Vista"
cp THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/"

# App icon from Resources/AppIcon.png (1024 px). Skipped, not fatal, if the tools aren't there.
if [[ -f Resources/AppIcon.png ]] && command -v iconutil >/dev/null; then
  ICONSET=build/AppIcon.iconset; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" || echo "warning: icon not made"
fi

if [[ -n "${NDI_DYLIB:-}" && -f "$NDI_DYLIB" ]]; then
  cp "$NDI_DYLIB" "$APP/Contents/Frameworks/libndi.dylib"
  LIC="$(dirname "$NDI_DYLIB")/libndi_licenses.txt"
  [[ -f "$LIC" ]] && cp "$LIC" "$APP/Contents/Resources/libndi_licenses.txt"
  echo "NDI library included: $(lipo -archs "$APP/Contents/Frameworks/libndi.dylib" 2>/dev/null || echo '?')"
else
  echo "warning: NDI_DYLIB not set or missing; Vista will run but show 'NDI unavailable'."
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.vista.backgrounds</string>
  <key>CFBundleName</key><string>Vista</string>
  <key>CFBundleDisplayName</key><string>Vista</string>
  <key>CFBundleExecutable</key><string>Vista</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Vista listens to your audio inputs (desk, interface or Dante adapter) so the background can move with the music. Nothing is recorded.</string>
  <key>NSAudioCaptureUsageDescription</key><string>Vista listens to ProPresenter's sound so the background can move with the music. ProPresenter keeps playing normally and nothing is recorded.</string>
  <key>NSLocalNetworkUsageDescription</key><string>Vista sends its picture to ProPresenter with NDI, and lets phones on your network use its web remote.</string>
  <key>NSBonjourServices</key><array><string>_ndi._tcp</string></array>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Vista show</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>CFBundleTypeExtensions</key><array><string>vista</string></array>
    <key>LSHandlerRank</key><string>Owner</string>
  </dict></array>
</dict></plist>
PLIST

# Sign the app only (no --deep), so the NDI library keeps its publisher's signature.
codesign --force --sign - "$APP/Contents/MacOS/Vista" >/dev/null 2>&1 || echo "warning: ad-hoc signing of the executable failed"
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "warning: ad-hoc signing failed"
codesign --verify --verbose=1 "$APP" 2>&1 | tail -2 || true

echo "Packaging…"
cp README-FIRST.txt build/dmg/ 2>/dev/null || true
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Vista" -srcfolder build/dmg -ov -format UDZO Vista.dmg >/dev/null
# For the in-app updater: the app as a zip, plus a small description of this build.
ditto -c -k --keepParent "$APP" Vista.zip
NOTES="$(git log -1 --format=%s 2>/dev/null | sed 's/"/\\"/g' || true)"
cat > latest.json <<JSON
{"build": ${BUILD}, "version": "${VERSION}", "notes": "${NOTES}",
 "zip": "https://github.com/${REPO}/releases/download/vista-latest/Vista.zip"}
JSON
echo "Done: $PWD/Vista.dmg"
