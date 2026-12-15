#!/bin/bash
# Installs Voice Studio for the current user only (no sudo): ~/.local/share/voice-studio, plus a menu entry.
set -euo pipefail
cd "$(dirname "$0")"
command -v python3 >/dev/null || { echo "Voice Studio needs python3. Install it with your package manager first." >&2; exit 1; }
DEST="$HOME/.local/share/voice-studio"
rm -rf "$DEST"; mkdir -p "$DEST" "$HOME/.local/bin" "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/scalable/apps"
cp -r voice-studio web VERSION "$DEST/"
ln -sf "$DEST/voice-studio" "$HOME/.local/bin/voice-studio"
sed "s|^Exec=.*|Exec=$DEST/voice-studio|" voice-studio.desktop > "$HOME/.local/share/applications/voice-studio.desktop"
cp voice-studio.svg "$HOME/.local/share/icons/hicolor/scalable/apps/voice-studio.svg"
command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
echo "Installed Voice Studio $(cat VERSION). Open it from your app menu, or run: voice-studio"
