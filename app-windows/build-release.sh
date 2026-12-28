#!/usr/bin/env bash
set -euo pipefail

# Builds Windows x64 standard NSIS Setup installer into top-level releases/ folder:
#   releases/SkrepaTunnel-v<VERSION>-windows-amd64-setup.exe
#   releases/SHA256SUMS.txt

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$APP_DIR/.." && pwd)"
VERSION="${1:-${VERSION:-1.0.0}}"
BUILD_STAGE="$APP_DIR/build/SkrepaTunnel-Windows"
RELEASE_DIR="$PROJECT_ROOT/releases"
SETUP_NAME="SkrepaTunnel-v${VERSION}-windows-amd64-setup.exe"

if ! command -v makensis >/dev/null 2>&1; then
  echo "ERROR: makensis not found (install via: brew install makensis)" >&2
  exit 1
fi

VERSION="$VERSION" "$APP_DIR/build-app.sh"

echo "=== Building standard Windows Setup installer into releases/ (v${VERSION}) ==="
mkdir -p "$RELEASE_DIR"
rm -f "$RELEASE_DIR/$SETUP_NAME"

makensis \
  -DVERSION="$VERSION" \
  -DSTAGE_DIR="$BUILD_STAGE" \
  -DOUT_FILE="$RELEASE_DIR/$SETUP_NAME" \
  "$APP_DIR/scripts/installer.nsi"

# Regenerate SHA256SUMS.txt across all release files in releases/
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
