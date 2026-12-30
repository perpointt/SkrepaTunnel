#!/usr/bin/env bash
set -euo pipefail

# Non-TUN transport test (zero Python dependency when invoked with SkrepaTunnel builder binary).
DATA_DIR="${1:-${SKREPA_DATA_DIR:-$HOME/Library/Application Support/SkrepaTunnel}}"
APP_BIN="${2:-/usr/local/libexec/skrepa-builder}"
SINGBOX="${3:-/usr/local/libexec/skrepa-singbox}"
PREBUILT_CFG="${4:-}"

if [[ ! -x "$APP_BIN" && -x "/Applications/SkrepaTunnel.app/Contents/MacOS/SkrepaTunnel" ]]; then
  APP_BIN="/Applications/SkrepaTunnel.app/Contents/MacOS/SkrepaTunnel"
fi
if [[ ! -x "$SINGBOX" && -x "/opt/homebrew/bin/sing-box" ]]; then
  SINGBOX="/opt/homebrew/bin/sing-box"
fi

if [[ ! -x "$SINGBOX" ]]; then
  echo "ERROR: sing-box binary not found at $SINGBOX" >&2
  exit 1
fi
if [[ ! -x "$APP_BIN" ]]; then
  echo "ERROR: SkrepaTunnel binary not found at $APP_BIN" >&2
  exit 1
fi

LOG=$(mktemp /tmp/skrepa-test-transports.XXXXXX.log)
SB_PID=""
cleanup() {
  if [[ -n "$SB_PID" ]]; then
    kill "$SB_PID" 2>/dev/null || true
  fi
  rm -f "$LOG"
}
trap cleanup EXIT

if [[ -n "$PREBUILT_CFG" && -f "$PREBUILT_CFG" ]]; then
  CFG="$PREBUILT_CFG"
else
  CFG="${DATA_DIR}/secrets/client-socks-test.json"
  "$APP_BIN" --build-config --data-dir "$DATA_DIR" --singbox "$SINGBOX" >/dev/null
fi

"$SINGBOX" run -c "$CFG" > "$LOG" 2>&1 &
SB_PID=$!

sleep 2
if ! kill -0 "$SB_PID" 2>/dev/null; then
  echo "ERROR: sing-box test instance exited early:"
  cat "$LOG"
  exit 1
fi

check_transport() {
  local name="$1"
  local port="$2"
  echo "=== ${name} ==="
  local ip
  if ip=$(curl -sS --max-time 15 --socks5-hostname "127.0.0.1:${port}" "https://api.ipify.org" 2>&1); then
    echo "  Exit IP: $ip"
  else
    echo "  FAIL IP: $ip"
    return 0
  fi
  for url in "https://chatgpt.com/cdn-cgi/trace" "https://claude.ai/cdn-cgi/trace" "https://www.reddit.com/"; do
    local res
    res=$(curl -sS -o /dev/null -w "%{http_code} %{time_total}s" --max-time 15 -A "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36" --socks5-hostname "127.0.0.1:${port}" "$url" 2>&1 || echo "ERR")
    echo "  $url -> $res"
  done
  local spd
  spd=$(curl -sS -o /dev/null -w "%{speed_download} B/s (%{time_total}s)" --max-time 25 --socks5-hostname "127.0.0.1:${port}" "https://speed.cloudflare.com/__down?bytes=5000000" 2>&1 || echo "ERR")
  echo "  5MB speed -> $spd"
}

while IFS='|' read -r idx name; do
  [[ -z "$idx" ]] && continue
  port=$((10891 + idx))
  check_transport "$name" "$port"
done < <("$APP_BIN" --list-profiles --data-dir "$DATA_DIR")
