#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION_VALUE="${1:-$(tr -d '[:space:]' < VERSION)}"
VERSION_VALUE="${VERSION_VALUE#v}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"

DERIVED_DATA="${DERIVED_DATA:-/tmp/TouchPadReleaseDerivedData}"
DIST_DIR="$ROOT_DIR/dist"

echo "==> Building TouchPad v${VERSION_VALUE} (build ${BUILD_NUMBER})"
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

xcodebuild \
  -project TouchPad.xcodeproj \
  -scheme TouchPad \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION_VALUE" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  clean build

APP_PATH="$DERIVED_DATA/Build/Products/Release/TouchPad.app"
if [ ! -d "$APP_PATH" ]; then
  echo "error: Built app not found at $APP_PATH" >&2
  exit 1
fi

cp -R "$APP_PATH" "$DIST_DIR/TouchPad.app"
codesign --force --deep --sign - "$DIST_DIR/TouchPad.app"

echo "==> Packaging ZIP archives"
(
  cd "$DIST_DIR"
  ditto -c -k --sequesterRsrc --keepParent "TouchPad.app" "TouchPad-macOS.zip"
  cp "TouchPad-macOS.zip" "TouchPad-v${VERSION_VALUE}-macOS.zip"
)

echo "==> Creating DMG image"
DMG_STAGING="$DIST_DIR/dmg-root"
mkdir -p "$DMG_STAGING"
cp -R "$DIST_DIR/TouchPad.app" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create \
  -volname "TouchPad ${VERSION_VALUE}" \
  -srcfolder "$DMG_STAGING" \
  -ov -format UDZO \
  "$DIST_DIR/TouchPad-v${VERSION_VALUE}-macOS.dmg"
cp "$DIST_DIR/TouchPad-v${VERSION_VALUE}-macOS.dmg" "$DIST_DIR/TouchPad-macOS.dmg"
rm -rf "$DMG_STAGING"

echo "==> Checksums"
(
  cd "$DIST_DIR"
  shasum -a 256 TouchPad-*.zip TouchPad-*.dmg > SHA256SUMS.txt
  cat SHA256SUMS.txt
)

echo "==> Done! Artifacts written to $DIST_DIR"
