#!/usr/bin/env bash
# Rebuilds custom AnhEmEverlas (In-Window Menu Bar + POD/CMYK Studio + Dynamic Clipart + 1-Click PSD)
# in Release mode, re-signs Sparkle.framework + AnhEmEverlas.app consistently for local execution,
# syncs the 6 official ICC profiles, and installs into /Applications/AnhEmEverlas.app.
set -euo pipefail

STUDIO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$( [ -d "$STUDIO/repo" ] && echo "$STUDIO/repo" || cd "$STUDIO/.." && pwd )"
DERIVED="/tmp/anhemeverlas-release-build"

cd "$REPO"
xcodebuild -project Compositor.xcodeproj \
  -scheme Compositor \
  -destination 'platform=macOS,arch=arm64' \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  CODE_SIGN_IDENTITY="-" \
  DEVELOPMENT_TEAM="" \
  ENABLE_HARDENED_RUNTIME=NO \
  build

APP="$DERIVED/Build/Products/Release/AnhEmEverlas.app"
codesign --force --deep --sign - --timestamp=none "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"

killall AnhEmEverlas 2>/dev/null || true
killall Compositor 2>/dev/null || true
sleep 1

mkdir -p "$STUDIO/backups" "$HOME/Library/Application Support/CMYK Profiles"
if [ ! -d "$STUDIO/backups/Compositor-v1.7.1-official.app" ] && [ -d /Applications/Compositor.app ]; then
  cp -R /Applications/Compositor.app "$STUDIO/backups/Compositor-v1.7.1-official.app"
fi

cp -f "$STUDIO/icc-profiles/"*.icc "$HOME/Library/Application Support/CMYK Profiles/" 2>/dev/null || true
rm -rf /Applications/AnhEmEverlas.app
cp -R "$APP" /Applications/AnhEmEverlas.app
codesign --verify --deep --strict /Applications/AnhEmEverlas.app
rm -rf "$DERIVED"

echo "Built and installed AnhEmEverlas -> /Applications/AnhEmEverlas.app"
