#!/usr/bin/env bash
set -euo pipefail

# Builds standalone Linux (Ubuntu/Debian) .deb package and portable .tar.gz:
#   <OUT_DIR>/SkrepaTunnel-v<VERSION>-linux-<ARCH>.deb
#   <OUT_DIR>/SkrepaTunnel-v<VERSION>-linux-<ARCH>.tar.gz

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT_ROOT="$(cd "$APP_DIR/.." && pwd)"

VERSION="${1:-${VERSION:-1.0.0}}"
ARCH="${2:-$(dpkg --print-architecture 2>/dev/null || echo amd64)}"
OUT_DIR="${3:-$PROJECT_ROOT/dist}"

CACHE_DIR="$APP_DIR/.cache"
BUILD_OUT="$APP_DIR/build/linux-${ARCH}"
DEB_ROOT="$BUILD_OUT/deb-root"
TAR_STAGE="$BUILD_OUT/SkrepaTunnel-v${VERSION}-linux-${ARCH}"

SINGBOX_VERSION="${SINGBOX_VERSION:-1.14.4}"
DEB_NAME="SkrepaTunnel-v${VERSION}-linux-${ARCH}.deb"
TAR_NAME="SkrepaTunnel-v${VERSION}-linux-${ARCH}.tar.gz"

mkdir -p "$CACHE_DIR" "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

echo "=== 1. Resolving sing-box ${SINGBOX_VERSION} for linux/${ARCH} ==="
TMP_EXTRACT="$(mktemp -d)"
trap 'rm -rf "$TMP_EXTRACT"' EXIT

SINGBOX_SRC="${SINGBOX_BIN:-}"
if [[ -z "$SINGBOX_SRC" ]]; then
  SINGBOX_TGZ="$CACHE_DIR/sing-box-${SINGBOX_VERSION}-linux-${ARCH}.tar.gz"
  if [[ ! -f "$SINGBOX_TGZ" ]]; then
    echo "Downloading sing-box ${SINGBOX_VERSION} for linux/${ARCH}..."
    curl -fsSL -o "$SINGBOX_TGZ" \
      "https://github.com/SagerNet/sing-box/releases/download/v${SINGBOX_VERSION}/sing-box-${SINGBOX_VERSION}-linux-${ARCH}.tar.gz"
  fi
  if [[ -n "${SINGBOX_SHA256:-}" ]]; then
    ACTUAL_SHA="$(sha256sum "$SINGBOX_TGZ" | awk '{print $1}')"
    if [[ "$ACTUAL_SHA" != "$SINGBOX_SHA256" ]]; then
      echo "ERROR: sing-box linux/${ARCH} SHA-256 mismatch!" >&2
      exit 1
    fi
  fi
  tar -xzf "$SINGBOX_TGZ" -C "$TMP_EXTRACT"
  SINGBOX_SRC="$(find "$TMP_EXTRACT" -type f -name 'sing-box' | head -n 1)"
fi

if [[ -z "$SINGBOX_SRC" || ! -x "$SINGBOX_SRC" ]]; then
  echo "ERROR: sing-box binary not found for linux/${ARCH}" >&2
  exit 1
fi

echo "=== 2. Compiling Go + GTK3/WebKit2GTK binary (linux/${ARCH}) ==="
rm -rf "$BUILD_OUT"
mkdir -p "$BUILD_OUT"
(
  cd "$APP_DIR"
  CGO_ENABLED=1 \
  GOOS=linux \
  GOARCH="$ARCH" \
    go build -trimpath -ldflags="-s -w -X main.AppVersion=${VERSION}" \
    -o "$BUILD_OUT/skrepatunnel" \
    ./cmd/skrepatunnel
)
chmod 755 "$BUILD_OUT/skrepatunnel"

echo "=== 3. Preparing default Linux vpn-rules.json ==="
python3 - "$PROJECT_ROOT/client-mac/vpn-rules.json" "$BUILD_OUT/vpn-rules.json" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1], encoding="utf-8"))
cfg["vpn_process_names"] = ["telegram-desktop"]
cfg["vpn_domains"] = []
cfg["_comment"] = "Редактируемый список сайтов, IP и приложений, которые ВСЕГДА идут через VPN. Всё остальное идёт напрямую."
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
    f.write("\n")
PY

echo "=== 4. Building .deb package (${DEB_NAME}) ==="
mkdir -p \
  "$DEB_ROOT/DEBIAN" \
  "$DEB_ROOT/usr/bin" \
  "$DEB_ROOT/usr/lib/skrepatunnel/bin" \
  "$DEB_ROOT/usr/lib/skrepatunnel/defaults" \
  "$DEB_ROOT/usr/lib/skrepatunnel/rulesets" \
  "$DEB_ROOT/usr/lib/skrepatunnel/scripts" \
  "$DEB_ROOT/usr/share/applications" \
  "$DEB_ROOT/usr/share/icons/hicolor/scalable/apps"

cp "$BUILD_OUT/skrepatunnel" "$DEB_ROOT/usr/lib/skrepatunnel/skrepatunnel"
chmod 755 "$DEB_ROOT/usr/lib/skrepatunnel/skrepatunnel"

cp -L "$SINGBOX_SRC" "$DEB_ROOT/usr/lib/skrepatunnel/bin/sing-box"
chmod 755 "$DEB_ROOT/usr/lib/skrepatunnel/bin/sing-box"

cp "$BUILD_OUT/vpn-rules.json" "$DEB_ROOT/usr/lib/skrepatunnel/defaults/vpn-rules.json"
cp "$APP_DIR/assets/icons/icon_256.png" "$DEB_ROOT/usr/lib/skrepatunnel/skrepatunnel.png"

for script in skrepa-ctl install-system.sh uninstall-system.sh; do
  cp "$PROJECT_ROOT/client-linux/$script" "$DEB_ROOT/usr/lib/skrepatunnel/scripts/$script"
  chmod 755 "$DEB_ROOT/usr/lib/skrepatunnel/scripts/$script"
done

if [[ -d "$PROJECT_ROOT/client-mac/rulesets" ]]; then
  cp "$PROJECT_ROOT/client-mac/rulesets"/*.srs "$DEB_ROOT/usr/lib/skrepatunnel/rulesets/" 2>/dev/null || true
fi

# Launcher script in /usr/bin/skrepatunnel
cat > "$DEB_ROOT/usr/bin/skrepatunnel" <<'EOF'
#!/usr/bin/env bash
exec /usr/lib/skrepatunnel/skrepatunnel "$@"
EOF
chmod 755 "$DEB_ROOT/usr/bin/skrepatunnel"

# Desktop entry (Ubuntu Applications menu)
cat > "$DEB_ROOT/usr/share/applications/skrepatunnel.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=SkrepaTunnel
GenericName=Personal Cascade VPN
GenericName[ru]=Персональный VPN-клиент
Comment=Personal cascade VPN with split tunneling and nftables Kill Switch
Comment[ru]=Персональный каскадный VPN с раздельной маршрутизацией и Kill Switch
Exec=/usr/bin/skrepatunnel
Icon=skrepatunnel
Terminal=false
Categories=Network;VPN;
StartupNotify=true
StartupWMClass=skrepatunnel
EOF
chmod 644 "$DEB_ROOT/usr/share/applications/skrepatunnel.desktop"

# Hicolor icons
for sz in 16 32 48 64 128 256 512; do
  dir="$DEB_ROOT/usr/share/icons/hicolor/${sz}x${sz}/apps"
  mkdir -p "$dir"
  cp "$APP_DIR/assets/icons/icon_${sz}.png" "$dir/skrepatunnel.png"
done
cp "$APP_DIR/assets/icon.svg" "$DEB_ROOT/usr/share/icons/hicolor/scalable/apps/skrepatunnel.svg"

INSTALLED_KB=$(du -sk "$DEB_ROOT/usr" | awk '{print $1}')

cat > "$DEB_ROOT/DEBIAN/control" <<EOF
Package: skrepatunnel
Version: ${VERSION}
Section: net
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_KB}
Maintainer: SkrepaTunnel <https://github.com/perpointt/SkrepaTunnel>
Homepage: https://github.com/perpointt/SkrepaTunnel
Depends: libgtk-3-0 | libgtk-3-0t64, libwebkit2gtk-4.1-0, libayatana-appindicator3-1, pkexec | policykit-1, nftables, iproute2, curl, sudo
Description: Personal cascade VPN client with split tunneling and Kill Switch
 SkrepaTunnel embeds sing-box, 21 local routing rule-sets (.srs), live
 connection inspector, server profile manager, and an atomic nftables
 Kill Switch.
EOF

cat > "$DEB_ROOT/DEBIAN/postinst" <<'EOF'
#!/usr/bin/env bash
set -e
if [ "$1" = "configure" ]; then
  /usr/lib/skrepatunnel/scripts/install-system.sh --app-dir /usr/lib/skrepatunnel || true
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database -q /usr/share/applications || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
  fi
fi
exit 0
EOF
chmod 755 "$DEB_ROOT/DEBIAN/postinst"

cat > "$DEB_ROOT/DEBIAN/prerm" <<'EOF'
#!/usr/bin/env bash
set -e
if [ "$1" = "remove" ] || [ "$1" = "purge" ]; then
  if [ -x /usr/libexec/skrepatunnel/skrepa-ctl ]; then
    /usr/libexec/skrepatunnel/skrepa-ctl emergency-off || true
  fi
  pkill -TERM -x skrepatunnel 2>/dev/null || true
fi
exit 0
EOF
chmod 755 "$DEB_ROOT/DEBIAN/prerm"

cat > "$DEB_ROOT/DEBIAN/postrm" <<'EOF'
#!/usr/bin/env bash
set -e
if [ "$1" = "purge" ]; then
  /usr/lib/skrepatunnel/scripts/uninstall-system.sh 2>/dev/null || true
  rm -f /etc/systemd/system/skrepatunnel-singbox.service /etc/sudoers.d/skrepatunnel /etc/skrepatunnel.conf /var/log/skrepatunnel-singbox.log
  rm -rf /usr/libexec/skrepatunnel /var/lib/skrepatunnel
  if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    systemctl daemon-reload || true
  fi
fi
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications || true
fi
exit 0
EOF
chmod 755 "$DEB_ROOT/DEBIAN/postrm"

rm -f "$OUT_DIR/$DEB_NAME"
dpkg-deb --root-owner-group --build "$DEB_ROOT" "$OUT_DIR/$DEB_NAME"

echo "=== 5. Building portable .tar.gz (${TAR_NAME}) ==="
mkdir -p "$TAR_STAGE"
cp -R "$DEB_ROOT/usr/lib/skrepatunnel/." "$TAR_STAGE/"
cat > "$TAR_STAGE/README-LINUX.txt" <<EOF
SkrepaTunnel v${VERSION} (Linux ${ARCH})
========================================

Рекомендуемый способ установки на Ubuntu / Debian:
  sudo apt install ./SkrepaTunnel-v${VERSION}-linux-${ARCH}.deb

Запуск из портативного архива:
  ./skrepatunnel
  (нажми «Настроить систему» внутри приложения — запросит пароль один раз)

Аварийный сброс сети:
  sudo /usr/libexec/skrepatunnel/skrepa-ctl emergency-off
EOF

rm -f "$OUT_DIR/$TAR_NAME"
tar -C "$BUILD_OUT" -czf "$OUT_DIR/$TAR_NAME" "$(basename "$TAR_STAGE")"

echo "OK: Built Linux (${ARCH}) artifacts:"
ls -lh "$OUT_DIR/$DEB_NAME" "$OUT_DIR/$TAR_NAME"
