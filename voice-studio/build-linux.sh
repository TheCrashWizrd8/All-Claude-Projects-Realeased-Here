#!/bin/bash
# Builds the Linux downloads: VoiceStudio-linux.deb (Debian/Ubuntu) and VoiceStudio-linux.tar.gz (any distro).
set -euo pipefail
cd "$(dirname "$0")"

BUILD="${BUILD_NUMBER:-1}"
VERSION="1.${BUILD}"
rm -rf build-linux VoiceStudio-linux.deb VoiceStudio-linux.tar.gz

# Any distro: unpack and run ./install.sh (per-user, no sudo), or just ./voice-studio
T=build-linux/tar/voice-studio
mkdir -p "$T"
cp linux/voice-studio linux/install.sh linux/voice-studio.desktop linux/voice-studio.svg "$T/"
cp -r web "$T/web"
echo "$VERSION" > "$T/VERSION"
tar -C build-linux/tar -czf VoiceStudio-linux.tar.gz voice-studio

# Debian / Ubuntu package
D=build-linux/deb
mkdir -p "$D/DEBIAN" "$D/usr/lib/voice-studio" "$D/usr/bin" "$D/usr/share/applications" "$D/usr/share/icons/hicolor/scalable/apps"
cp linux/voice-studio "$D/usr/lib/voice-studio/"
cp -r web "$D/usr/lib/voice-studio/web"
ln -s ../lib/voice-studio/voice-studio "$D/usr/bin/voice-studio"
cp linux/voice-studio.desktop "$D/usr/share/applications/"
cp linux/voice-studio.svg "$D/usr/share/icons/hicolor/scalable/apps/"
cat > "$D/DEBIAN/control" <<CONTROL
Package: voice-studio
Version: ${VERSION}
Architecture: all
Maintainer: Voice Studio <noreply@users.noreply.github.com>
Depends: python3
Recommends: google-chrome-stable | microsoft-edge-stable | chromium | chromium-browser
Section: sound
Priority: optional
Description: Live audio cleanup, captions and speaker separation
 Cleans up microphone audio, shows live captions and labels each speaker.
 Runs locally and opens in its own browser app window.
CONTROL
dpkg-deb --root-owner-group --build "$D" VoiceStudio-linux.deb >/dev/null
echo "Done: $PWD/VoiceStudio-linux.deb and $PWD/VoiceStudio-linux.tar.gz"
