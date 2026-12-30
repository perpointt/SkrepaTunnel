#!/usr/bin/env bash
set -euo pipefail

# Cross-compiles a 100% standalone, zero-dependency Windows x64 SkrepaTunnel portable folder
# from macOS using Go (CGO_ENABLED=0), embedding WebView2Loader, icon, manifest,
# sing-box.exe (1.14.4), wintun.dll (0.14.1), default rules, and 21 local .srs rule-sets.

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$APP_DIR/.." && pwd)"
CACHE_DIR="$APP_DIR/.cache"
BUILD_OUT="$APP_DIR/build/SkrepaTunnel-Windows"
VERSION="${VERSION:-1.0.0}"

SINGBOX_VERSION="${SINGBOX_VERSION:-1.14.4}"
SINGBOX_ZIP="$CACHE_DIR/sing-box-${SINGBOX_VERSION}-windows-amd64.zip"
WINTUN_ZIP="$CACHE_DIR/wintun-0.14.1.zip"

mkdir -p "$CACHE_DIR"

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
  ACTUAL_SINGBOX_SHA="$(shasum -a 256 "$SINGBOX_ZIP" | awk '{print $1}')"
  if [[ "$ACTUAL_SINGBOX_SHA" != "$EXPECTED_SINGBOX_SHA" ]]; then
    echo "ERROR: sing-box-${SINGBOX_VERSION}-windows-amd64.zip SHA-256 mismatch!" >&2
    echo "  expected: $EXPECTED_SINGBOX_SHA" >&2
    echo "  actual:   $ACTUAL_SINGBOX_SHA" >&2
    exit 1
  fi
fi

EXPECTED_WINTUN_SHA="07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51"
ACTUAL_WINTUN_SHA="$(shasum -a 256 "$WINTUN_ZIP" | awk '{print $1}')"
if [[ "$ACTUAL_WINTUN_SHA" != "$EXPECTED_WINTUN_SHA" ]]; then
  echo "ERROR: wintun-0.14.1.zip SHA-256 mismatch!" >&2
  echo "  expected: $EXPECTED_WINTUN_SHA" >&2
  echo "  actual:   $ACTUAL_WINTUN_SHA" >&2
  exit 1
fi

echo "=== 2. Generating AppIcon.ico and Windows x64 COFF resource (.syso) ==="
rm -rf "$BUILD_OUT"
mkdir -p "$BUILD_OUT/bin" "$BUILD_OUT/defaults" "$BUILD_OUT/rulesets"
python3 "$APP_DIR/scripts/gen_assets.py" \
  "$BUILD_OUT/AppIcon.ico" \
  "$APP_DIR/cmd/skrepatunnel/resource_windows_amd64.syso"

echo "=== 3. Cross-compiling SkrepaTunnel.exe (GOOS=windows GOARCH=amd64 CGO_ENABLED=0) ==="
(
  cd "$APP_DIR"
  GOOS=windows GOARCH=amd64 CGO_ENABLED=0 \
    go build -trimpath -ldflags="-H=windowsgui -s -w -X main.AppVersion=${VERSION}" \
    -o "$BUILD_OUT/SkrepaTunnel.exe" \
    ./cmd/skrepatunnel
)
rm -f "$APP_DIR/cmd/skrepatunnel/resource_windows_amd64.syso"

echo "=== 4. Packaging sing-box.exe, libcronet.dll, wintun.dll, rules, and 21 .srs databases ==="
TMP_EXTRACT="$(mktemp -d)"
trap 'rm -rf "$TMP_EXTRACT"' EXIT

unzip -q "$SINGBOX_ZIP" -d "$TMP_EXTRACT/sb"
SB_DIR="$(find "$TMP_EXTRACT/sb" -maxdepth 1 -type d -name 'sing-box-*' | head -n 1)"
cp "$SB_DIR/sing-box.exe" "$BUILD_OUT/bin/sing-box.exe"
if [[ -f "$SB_DIR/libcronet.dll" ]]; then
  cp "$SB_DIR/libcronet.dll" "$BUILD_OUT/bin/libcronet.dll"
fi

unzip -q "$WINTUN_ZIP" "wintun/bin/amd64/wintun.dll" -d "$TMP_EXTRACT/wt"
cp "$TMP_EXTRACT/wt/wintun/bin/amd64/wintun.dll" "$BUILD_OUT/bin/wintun.dll"

# Copy emergency recovery script (CRLF line endings for Windows cmd.exe)
python3 - "$APP_DIR/scripts/emergency-reset.bat" "$BUILD_OUT/emergency-reset.bat" <<'PY'
import sys
data = open(sys.argv[1], "rb").read().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
open(sys.argv[2], "wb").write(data)
PY

# Generate Windows default vpn-rules.json (Telegram.exe instead of macOS Telegram)
python3 - "$PROJECT_ROOT/client-mac/vpn-rules.json" "$BUILD_OUT/defaults/vpn-rules.json" <<'PY'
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
  cp "$PROJECT_ROOT/client-mac/rulesets"/*.srs "$BUILD_OUT/rulesets/" 2>/dev/null || true
fi
SRS_COUNT=$(ls -1 "$BUILD_OUT/rulesets"/*.srs 2>/dev/null | wc -l | tr -d ' ')

cat > "$BUILD_OUT/README-WINDOWS.txt" <<EOF
SkrepaTunnel v${VERSION} (Windows x64)
=====================================

Быстрый старт:
1. Запусти SkrepaTunnel (из меню «Пуск», с рабочего стола или из папки установки).
2. Нажми «Настроить систему» (подтверди окно UAC Windows — права администратора нужны для Wintun VPN-адаптера и Kill Switch).
3. Перейди во вкладку «Серверы» -> «Импорт по ссылке» (hy2://, vless://, anytls://) или добавь сервер вручную.
4. Нажми «Включить VPN»!

Закрытие окна сворачивает приложение в системный трей (рядом с часами), VPN продолжает работать.
Для полного выхода нажми правой кнопкой по иконке в трее -> «Выйти».

Аварийное восстановление сети (если пропал интернет):
Запусти emergency-reset.bat от имени администратора (лежит рядом с SkrepaTunnel.exe)
или выполни в терминале администратора: SkrepaTunnel.exe --emergency-off

Данные и профили хранятся в: %APPDATA%\SkrepaTunnel\
EOF

echo "OK: Built standalone Windows bundle at $BUILD_OUT (sing-box ${SINGBOX_VERSION} + wintun 0.14.1 + ${SRS_COUNT} .srs rule-sets)"
ls -lh "$BUILD_OUT" "$BUILD_OUT/bin"
