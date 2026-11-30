#!/bin/bash
# Builds File Sorter.app and packages it as FileSorter.dmg. No sudo/admin needed.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode is required. Install it from the App Store, open it once, then re-run this script." >&2
  exit 1
fi

if [ ! -d MacFileSorter.xcodeproj ]; then
  if ! command -v xcodegen >/dev/null; then
    echo "XcodeGen is required to generate the project: brew install xcodegen" >&2
    exit 1
  fi
  xcodegen
fi

rm -rf build FileSorter.dmg
echo "Building…"
xcodebuild -project MacFileSorter.xcodeproj -target MacFileSorter -configuration Release \
  SYMROOT="$PWD/build/sym" CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" \
  CURRENT_PROJECT_VERSION="${BUILD_NUMBER:-1}" MARKETING_VERSION="2.${BUILD_NUMBER:-1}" \
  -quiet build

APP="build/sym/Release/MacFileSorter.app"
[ -d "$APP" ] || { echo "Build finished but $APP was not found." >&2; exit 1; }

echo "Packaging…"
mkdir -p build/dmg
cp -R "$APP" "build/dmg/File Sorter.app"
ln -s /Applications build/dmg/Applications
hdiutil create -volname "File Sorter" -srcfolder build/dmg -ov -format UDZO FileSorter.dmg >/dev/null

# For the in-app updater: the app as a zip, plus a small description of this build.
rm -f FileSorter.zip latest.json
ditto -c -k --keepParent "build/dmg/File Sorter.app" FileSorter.zip
NOTES="$(git log -1 --format=%s 2>/dev/null | sed 's/"/\\"/g' || true)"
cat > latest.json <<JSON
{"build": ${BUILD_NUMBER:-1}, "version": "2.${BUILD_NUMBER:-1}", "notes": "${NOTES}",
 "zip": "https://github.com/TheCrashWizrd8/All-Claude-Projects-Realeased-Here/releases/download/file-sorter-latest/FileSorter.zip"}
JSON

echo "Done: $PWD/FileSorter.dmg"
[ -z "${CI:-}" ] && open -R FileSorter.dmg || true
