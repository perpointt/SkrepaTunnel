#!/usr/bin/env bash
set -euo pipefail

# Builds standalone macOS .app, drag-and-drop .dmg, and .zip (runs on macOS):
#   <OUT_DIR>/SkrepaTunnel-v<VERSION>-macos-<ARCH>.dmg
#   <OUT_DIR>/SkrepaTunnel-v<VERSION>-macos-<ARCH>.zip

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT_ROOT="$(cd "$APP_DIR/.." && pwd)"

VERSION="${1:-${VERSION:-1.0.0}}"
ARCH="${2:-$(uname -m | sed 's/x86_64/amd64/')}"
OUT_DIR="${3:-$PROJECT_ROOT/dist}"

CACHE_DIR="$APP_DIR/.cache"
BUILD_OUT="$APP_DIR/build/macos-${ARCH}"
APP_BUNDLE="$BUILD_OUT/SkrepaTunnel.app"
DMG_STAGE="$BUILD_OUT/dmg-stage"

SINGBOX_VERSION="${SINGBOX_VERSION:-1.14.4}"
DMG_NAME="SkrepaTunnel-v${VERSION}-macos-${ARCH}.dmg"
ZIP_NAME="SkrepaTunnel-v${VERSION}-macos-${ARCH}.zip"

mkdir -p "$CACHE_DIR" "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

echo "=== 1. Resolving sing-box ${SINGBOX_VERSION} for darwin/${ARCH} ==="
TMP_EXTRACT="$(mktemp -d)"
trap 'rm -rf "$TMP_EXTRACT"' EXIT

SINGBOX_SRC="${SINGBOX_BIN:-}"
if [[ -z "$SINGBOX_SRC" ]]; then
  SINGBOX_TGZ="$CACHE_DIR/sing-box-${SINGBOX_VERSION}-darwin-${ARCH}.tar.gz"
  if [[ ! -f "$SINGBOX_TGZ" ]]; then
    echo "Downloading sing-box ${SINGBOX_VERSION} for darwin/${ARCH}..."
    curl -fsSL -o "$SINGBOX_TGZ" \
      "https://github.com/SagerNet/sing-box/releases/download/v${SINGBOX_VERSION}/sing-box-${SINGBOX_VERSION}-darwin-${ARCH}.tar.gz"
  fi
  if [[ -n "${SINGBOX_SHA256:-}" ]]; then
    ACTUAL_SHA="$(shasum -a 256 "$SINGBOX_TGZ" | awk '{print $1}')"
    if [[ "$ACTUAL_SHA" != "$SINGBOX_SHA256" ]]; then
      echo "ERROR: sing-box darwin/${ARCH} SHA-256 mismatch!" >&2
      exit 1
    fi
  fi
  tar -xzf "$SINGBOX_TGZ" -C "$TMP_EXTRACT"
  SINGBOX_SRC="$(find "$TMP_EXTRACT" -type f -name 'sing-box' | head -n 1)"
fi

if [[ -z "$SINGBOX_SRC" || ! -x "$SINGBOX_SRC" ]]; then
  echo "ERROR: sing-box binary not found for darwin/${ARCH}" >&2
  exit 1
fi

echo "=== 2. Preparing SkrepaTunnel.app bundle structure (${ARCH}) ==="
rm -rf "$APP_BUNDLE" "$DMG_STAGE"
mkdir -p \
  "$APP_BUNDLE/Contents/MacOS" \
  "$APP_BUNDLE/Contents/Resources/bin" \
  "$APP_BUNDLE/Contents/Resources/scripts" \
  "$APP_BUNDLE/Contents/Resources/defaults" \
  "$APP_BUNDLE/Contents/Resources/rulesets"

echo "=== 3. Compiling Go + Cocoa/WKWebView binary (darwin/${ARCH}) ==="
(
  cd "$APP_DIR"
  CGO_ENABLED=1 \
  GOOS=darwin \
  GOARCH="$ARCH" \
  CGO_CFLAGS="-mmacosx-version-min=13.0" \
  CGO_LDFLAGS="-mmacosx-version-min=13.0" \
    go build -trimpath -ldflags="-s -w -X main.AppVersion=${VERSION}" \
    -o "$APP_BUNDLE/Contents/MacOS/SkrepaTunnel" \
    ./cmd/skrepatunnel
)
chmod 755 "$APP_BUNDLE/Contents/MacOS/SkrepaTunnel"

echo "=== 4. Embedding sing-box, helper scripts, default rules, and .srs databases ==="
cp -L "$SINGBOX_SRC" "$APP_BUNDLE/Contents/Resources/bin/sing-box"
chmod 755 "$APP_BUNDLE/Contents/Resources/bin/sing-box"

for script in skrepa-ctl install-system.sh uninstall-system.sh update-rulesets.sh test-transports.sh; do
  cp "$PROJECT_ROOT/client-mac/$script" "$APP_BUNDLE/Contents/Resources/scripts/$script"
  chmod 755 "$APP_BUNDLE/Contents/Resources/scripts/$script"
done

cp "$PROJECT_ROOT/client-mac/vpn-rules.json" "$APP_BUNDLE/Contents/Resources/defaults/vpn-rules.json"

if [[ -d "$PROJECT_ROOT/client-mac/rulesets" ]]; then
  cp "$PROJECT_ROOT/client-mac/rulesets"/*.srs "$APP_BUNDLE/Contents/Resources/rulesets/" 2>/dev/null || true
fi

echo "=== 5. Generating AppIcon.icns and Info.plist ==="
python3 "$APP_DIR/scripts/gen_assets.py" \
  macos \
  "$APP_DIR/assets/icons" \
  "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>ru</string>
  <key>CFBundleExecutable</key>
  <string>SkrepaTunnel</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>local.skrepatunnel.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>SkrepaTunnel</string>
  <key>CFBundleDisplayName</key>
  <string>SkrepaTunnel</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
  </dict>
</dict>
</plist>
PLIST

echo "=== 6. Signing SkrepaTunnel.app ==="
SIGN_ID="${CODESIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_ID" "$APP_BUNDLE/Contents/Resources/bin/sing-box"
codesign --force --deep --sign "$SIGN_ID" "$APP_BUNDLE"

echo "=== 7. Packaging .zip and drag-and-drop .dmg ==="
rm -f "$OUT_DIR/$ZIP_NAME" "$OUT_DIR/$DMG_NAME"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$OUT_DIR/$ZIP_NAME"

mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/SkrepaTunnel.app"
ln -s /Applications "$DMG_STAGE/Applications"

DMG_OK=0
for attempt in 1 2 3 4 5; do
  if hdiutil create \
    -volname "SkrepaTunnel ${VERSION}" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$OUT_DIR/$DMG_NAME" >/dev/null; then
    DMG_OK=1
    break
  fi
  echo "hdiutil create attempt ${attempt} failed (likely Spotlight Resource busy); retrying in 4s..." >&2
  hdiutil detach "/Volumes/SkrepaTunnel ${VERSION}" -force >/dev/null 2>&1 || true
  sleep 4
done
if [[ "$DMG_OK" -ne 1 ]]; then
  echo "ERROR: hdiutil create failed after 5 attempts" >&2
  exit 1
fi

rm -rf "$DMG_STAGE"

echo "OK: Built macOS (${ARCH}) artifacts:"
ls -lh "$OUT_DIR/$DMG_NAME" "$OUT_DIR/$ZIP_NAME"
