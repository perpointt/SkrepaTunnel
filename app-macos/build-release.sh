#!/usr/bin/env bash
set -euo pipefail

# Builds GitHub Release artifacts:
#   app-macos/release/SkrepaTunnel-v<VERSION>-arm64.dmg  (drag SkrepaTunnel.app -> Applications)
#   app-macos/release/SkrepaTunnel-v<VERSION>-arm64.zip
#   app-macos/release/SHA256SUMS.txt

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="${1:-${VERSION:-1.0.0}}"
BUILD_OUT="$APP_DIR/build"
APP_BUNDLE="$BUILD_OUT/SkrepaTunnel.app"
RELEASE_DIR="$APP_DIR/release"
DMG_STAGE="$BUILD_OUT/dmg-stage"

DMG_NAME="SkrepaTunnel-v${VERSION}-arm64.dmg"
ZIP_NAME="SkrepaTunnel-v${VERSION}-arm64.zip"

VERSION="$VERSION" "$APP_DIR/build-app.sh"

echo "=== Packaging GitHub Release artifacts (v${VERSION}) ==="
rm -rf "$RELEASE_DIR" "$DMG_STAGE"
mkdir -p "$RELEASE_DIR" "$DMG_STAGE"

# 1. ZIP archive (preserves permissions & macOS metadata)
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$RELEASE_DIR/$ZIP_NAME"

# 2. Drag-and-drop DMG with /Applications symlink
cp -R "$APP_BUNDLE" "$DMG_STAGE/SkrepaTunnel.app"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create \
  -volname "SkrepaTunnel ${VERSION}" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -format UDZO \
  "$RELEASE_DIR/$DMG_NAME" >/dev/null

rm -rf "$DMG_STAGE"

# 3. SHA-256 checksums
(
  cd "$RELEASE_DIR"
  shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt
)

echo ""
echo "=== Release artifacts ready for GitHub Releases ==="
ls -lh "$RELEASE_DIR"
cat "$RELEASE_DIR/SHA256SUMS.txt"
