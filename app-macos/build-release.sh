#!/usr/bin/env bash
set -euo pipefail

# Builds macOS arm64 release artifacts into top-level releases/ folder (ready to commit & push):
#   releases/SkrepaTunnel-v<VERSION>-macos-arm64.dmg  (drag SkrepaTunnel.app -> Applications)
#   releases/SkrepaTunnel-v<VERSION>-macos-arm64.zip
#   releases/SHA256SUMS.txt

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$APP_DIR/.." && pwd)"
VERSION="${1:-${VERSION:-1.0.0}}"
BUILD_OUT="$APP_DIR/build"
APP_BUNDLE="$BUILD_OUT/SkrepaTunnel.app"
RELEASE_DIR="$PROJECT_ROOT/releases"
DMG_STAGE="$BUILD_OUT/dmg-stage"

DMG_NAME="SkrepaTunnel-v${VERSION}-macos-arm64.dmg"
ZIP_NAME="SkrepaTunnel-v${VERSION}-macos-arm64.zip"

VERSION="$VERSION" "$APP_DIR/build-app.sh"

echo "=== Packaging macOS release artifacts into releases/ (v${VERSION}) ==="
rm -rf "$DMG_STAGE"
mkdir -p "$RELEASE_DIR" "$DMG_STAGE"
rm -f "$RELEASE_DIR/$DMG_NAME" "$RELEASE_DIR/$ZIP_NAME"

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

# 3. Regenerate SHA-256 checksums across all release artifacts in releases/
(
  cd "$RELEASE_DIR"
  files=(SkrepaTunnel-v*.dmg SkrepaTunnel-v*.zip SkrepaTunnel-v*.exe)
  existing=()
  for f in "${files[@]}"; do
    [[ -f "$f" ]] && existing+=("$f")
  done
  if [[ ${#existing[@]} -gt 0 ]]; then
    shasum -a 256 "${existing[@]}" > SHA256SUMS.txt
  fi
)

echo ""
echo "=== Release artifacts ready in releases/ ==="
ls -lh "$RELEASE_DIR"
cat "$RELEASE_DIR/SHA256SUMS.txt"
