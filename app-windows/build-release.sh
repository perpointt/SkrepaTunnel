#!/usr/bin/env bash
set -euo pipefail

# Builds Windows x64 release artifact into top-level releases/ folder (ready to commit & push):
#   releases/SkrepaTunnel-v<VERSION>-windows-amd64.zip
#   releases/SHA256SUMS.txt

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$APP_DIR/.." && pwd)"
VERSION="${1:-${VERSION:-1.0.0}}"
BUILD_STAGE="$APP_DIR/build/SkrepaTunnel-Windows"
RELEASE_DIR="$PROJECT_ROOT/releases"
ZIP_NAME="SkrepaTunnel-v${VERSION}-windows-amd64.zip"

VERSION="$VERSION" "$APP_DIR/build-app.sh"

echo "=== Packaging Windows release archive into releases/ (v${VERSION}) ==="
mkdir -p "$RELEASE_DIR"
rm -f "$RELEASE_DIR/$ZIP_NAME"

# Rename folder inside zip to SkrepaTunnel-v<VERSION>-windows-amd64
TMP_ZIP_STAGE="$(mktemp -d)"
trap 'rm -rf "$TMP_ZIP_STAGE"' EXIT
cp -R "$BUILD_STAGE" "$TMP_ZIP_STAGE/SkrepaTunnel"

(
  cd "$TMP_ZIP_STAGE"
  zip -rq -9 "$RELEASE_DIR/$ZIP_NAME" "SkrepaTunnel"
)

# Regenerate SHA256SUMS.txt across all release archives in releases/
(
  cd "$RELEASE_DIR"
  files=(SkrepaTunnel-v*.dmg SkrepaTunnel-v*.zip)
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
