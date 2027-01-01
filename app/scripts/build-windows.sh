#!/usr/bin/env bash
set -euo pipefail

# Builds standalone Windows x64 NSIS Setup installer (works on Linux AND macOS):
#   <OUT_DIR>/SkrepaTunnel-v<VERSION>-windows-amd64-setup.exe

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT_ROOT="$(cd "$APP_DIR/.." && pwd)"

VERSION="${1:-${VERSION:-1.0.0}}"
OUT_DIR="${2:-$PROJECT_ROOT/dist}"
CACHE_DIR="$APP_DIR/.cache"
BUILD_STAGE="$APP_DIR/build/SkrepaTunnel-Windows"
SETUP_NAME="SkrepaTunnel-v${VERSION}-windows-amd64-setup.exe"

SINGBOX_VERSION="${SINGBOX_VERSION:-1.14.4}"
SINGBOX_ZIP="$CACHE_DIR/sing-box-${SINGBOX_VERSION}-windows-amd64.zip"
WINTUN_ZIP="$CACHE_DIR/wintun-0.14.1.zip"

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

if ! command -v makensis >/dev/null 2>&1; then
  echo "ERROR: makensis not found (Linux: sudo apt install nsis | macOS: brew install makensis)" >&2
  exit 1
fi

mkdir -p "$CACHE_DIR" "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

if [[ ! -f "$SINGBOX_ZIP" ]]; then
  echo "Downloading sing-box ${SINGBOX_VERSION} for Windows amd64..."
  curl -fsSL -o "$SINGBOX_ZIP" \
    "https://github.com/SagerNet/sing-box/releases/download/v${SINGBOX_VERSION}/sing-box-${SINGBOX_VERSION}-windows-amd64.zip"
fi

if [[ ! -f "$WINTUN_ZIP" ]]; then
  echo "Downloading wintun 0.14.1..."
  curl -fsSL --max-time 30 -o "$WINTUN_ZIP" "https://www.wintun.net/builds/wintun-0.14.1.zip" || \
    curl -fsSL --max-time 30 -o "$WINTUN_ZIP" "https://web.archive.org/web/20240101000000id_/https://www.wintun.net/builds/wintun-0.14.1.zip"
fi

echo "=== 1. Verifying sing-box & wintun SHA-256 ==="
if [[ "$SINGBOX_VERSION" == "1.14.4" ]]; then
  EXPECTED_SINGBOX_SHA="${SINGBOX_SHA256:-99185d75d314a07dbba4a130c8ad986cbeb629a07927975636b341ca61f991df}"
else
  EXPECTED_SINGBOX_SHA="${SINGBOX_SHA256:-}"
fi
if [[ -n "$EXPECTED_SINGBOX_SHA" ]]; then
  ACTUAL_SINGBOX_SHA="$(sha256_file "$SINGBOX_ZIP")"
  if [[ "$ACTUAL_SINGBOX_SHA" != "$EXPECTED_SINGBOX_SHA" ]]; then
    echo "ERROR: sing-box-${SINGBOX_VERSION}-windows-amd64.zip SHA-256 mismatch!" >&2
    echo "  expected: $EXPECTED_SINGBOX_SHA" >&2
    echo "  actual:   $ACTUAL_SINGBOX_SHA" >&2
    exit 1
  fi
fi

EXPECTED_WINTUN_SHA="07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51"
ACTUAL_WINTUN_SHA="$(sha256_file "$WINTUN_ZIP")"
if [[ "$ACTUAL_WINTUN_SHA" != "$EXPECTED_WINTUN_SHA" ]]; then
  echo "ERROR: wintun-0.14.1.zip SHA-256 mismatch!" >&2
  echo "  expected: $EXPECTED_WINTUN_SHA" >&2
  echo "  actual:   $ACTUAL_WINTUN_SHA" >&2
  exit 1
fi

echo "=== 2. Generating AppIcon.ico and Windows x64 COFF resource (.syso) ==="
rm -rf "$BUILD_STAGE"
mkdir -p "$BUILD_STAGE/bin" "$BUILD_STAGE/defaults" "$BUILD_STAGE/rulesets"
python3 "$APP_DIR/scripts/gen_assets.py" \
  windows \
  "$APP_DIR/assets/icons" \
  "$BUILD_STAGE/AppIcon.ico" \
  "$APP_DIR/cmd/skrepatunnel/resource_windows_amd64.syso" \
  "$VERSION"

echo "=== 3. Cross-compiling SkrepaTunnel.exe (GOOS=windows GOARCH=amd64 CGO_ENABLED=0) ==="
(
  cd "$APP_DIR"
  GOOS=windows GOARCH=amd64 CGO_ENABLED=0 \
    go build -trimpath -ldflags="-H=windowsgui -s -w -X main.AppVersion=${VERSION}" \
    -o "$BUILD_STAGE/SkrepaTunnel.exe" \
    ./cmd/skrepatunnel
)
rm -f "$APP_DIR/cmd/skrepatunnel/resource_windows_amd64.syso"

echo "=== 4. Staging sing-box.exe, wintun.dll, default rules, and .srs databases ==="
TMP_EXTRACT="$(mktemp -d)"
trap 'rm -rf "$TMP_EXTRACT"' EXIT

unzip -q "$SINGBOX_ZIP" -d "$TMP_EXTRACT/sb"
SB_DIR="$(find "$TMP_EXTRACT/sb" -maxdepth 1 -type d -name 'sing-box-*' | head -n 1)"
cp "$SB_DIR/sing-box.exe" "$BUILD_STAGE/bin/sing-box.exe"
if [[ -f "$SB_DIR/libcronet.dll" ]]; then
  cp "$SB_DIR/libcronet.dll" "$BUILD_STAGE/bin/libcronet.dll"
fi

unzip -q "$WINTUN_ZIP" "wintun/bin/amd64/wintun.dll" -d "$TMP_EXTRACT/wt"
cp "$TMP_EXTRACT/wt/wintun/bin/amd64/wintun.dll" "$BUILD_STAGE/bin/wintun.dll"

python3 - "$APP_DIR/scripts/emergency-reset.bat" "$BUILD_STAGE/emergency-reset.bat" <<'PY'
import sys
data = open(sys.argv[1], "rb").read().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
open(sys.argv[2], "wb").write(data)
PY

python3 - "$PROJECT_ROOT/client-mac/vpn-rules.json" "$BUILD_STAGE/defaults/vpn-rules.json" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1], encoding="utf-8"))
cfg["vpn_process_names"] = ["Telegram.exe"]
cfg["vpn_domains"] = []
cfg["_comment"] = "Редактируемый список сайтов, IP и приложений, которые ВСЕГДА идут через VPN. Всё остальное идёт напрямую."
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
    f.write("\n")
PY

if [[ -d "$PROJECT_ROOT/client-mac/rulesets" ]]; then
  cp "$PROJECT_ROOT/client-mac/rulesets"/*.srs "$BUILD_STAGE/rulesets/" 2>/dev/null || true
fi

cat > "$BUILD_STAGE/README-WINDOWS.txt" <<EOF
SkrepaTunnel v${VERSION} (Windows x64)
=====================================

Быстрый старт:
1. Запусти SkrepaTunnel (из меню «Пуск», с рабочего стола или из папки установки).
2. Нажми «Настроить систему» (подтверди окно UAC Windows — права администратора нужны для Wintun VPN-адаптера и Kill Switch).
3. Перейди во вкладку «Серверы» -> «Импорт по ссылке» (hy2://, vless://, anytls://) или добавь сервер вручную.
4. Нажми «Включить VPN»!

Аварийное восстановление сети:
Запусти emergency-reset.bat от имени администратора или: SkrepaTunnel.exe --emergency-off

Данные и профили хранятся в: %APPDATA%\SkrepaTunnel
EOF

echo "=== 5. Building NSIS Windows Setup installer (${SETUP_NAME}) ==="
rm -f "$OUT_DIR/$SETUP_NAME"
makensis \
  -DVERSION="$VERSION" \
  -DSTAGE_DIR="$BUILD_STAGE" \
  -DOUT_FILE="$OUT_DIR/$SETUP_NAME" \
  "$APP_DIR/scripts/installer.nsi"

echo "OK: Built $OUT_DIR/$SETUP_NAME"
ls -lh "$OUT_DIR/$SETUP_NAME"
