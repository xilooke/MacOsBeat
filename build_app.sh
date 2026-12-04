#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

echo "Building MacOsBeat (release)..."
swift build -c release

APP_DIR="$ROOT_DIR/build/MacOsBeat.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

# Keep only the main bundle executable inside Contents/MacOS for clean TCC identity
cp ".build/release/MacOsBeat" "$MACOS/MacOsBeat"
cp ".build/release/macos-beat-cli" "$ROOT_DIR/build/macos-beat-cli"
cp "Resources/Info.plist" "$CONTENTS/Info.plist"
chmod +x "$MACOS/MacOsBeat" "$ROOT_DIR/build/macos-beat-cli"

if command -v xattr >/dev/null 2>&1; then
    xattr -cr "$APP_DIR" || true
fi

if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP_DIR"
    codesign --verify --deep --strict "$APP_DIR"
fi

# Install to internal local volume (/Applications or ~/Applications) so macOS TCC Input Monitoring
# can verify ownership & persist permissions properly (external volumes often have Owners: Disabled).
INSTALL_DIR="/Applications"
if [ ! -w "$INSTALL_DIR" ]; then
    INSTALL_DIR="$HOME/Applications"
    mkdir -p "$INSTALL_DIR"
fi
INSTALLED_APP="$INSTALL_DIR/MacOsBeat.app"
rm -rf "$INSTALLED_APP"
ditto "$APP_DIR" "$INSTALLED_APP"
if command -v xattr >/dev/null 2>&1; then
    xattr -cr "$INSTALLED_APP" || true
fi
if command -v codesign >/dev/null 2>&1; then
    codesign --verify --deep --strict "$INSTALLED_APP"
fi

# Clear any stale TCC CDHash entry from earlier builds so Input Monitoring binds cleanly to this bundle
tccutil reset ListenEvent com.kreo.beat >/dev/null 2>&1 || true

echo "Built app bundle at: $APP_DIR"
echo "Installed app at: $INSTALLED_APP"
