#!/usr/bin/env bash
set -euo pipefail

# Non-TUN transport test (zero Python dependency when invoked with SkrepaTunnel binary).
DATA_DIR="${1:-${SKREPA_DATA_DIR:-$HOME/Library/Application Support/SkrepaTunnel}}"
APP_BIN="${2:-/Applications/SkrepaTunnel.app/Contents/MacOS/SkrepaTunnel}"
SINGBOX="${3:-/usr/local/libexec/skrepa-singbox}"

if [[ ! -x "$SINGBOX" && -x "/opt/homebrew/bin/sing-box" ]]; then
  SINGBOX="/opt/homebrew/bin/sing-box"
fi

CFG="${DATA_DIR}/secrets/client-socks-test.json"
LOG="/tmp/skrepa-test-transports.log"

"$APP_BIN" --build-config --data-dir "$DATA_DIR" --singbox "$SINGBOX" >/dev/null

"$SINGBOX" run -c "$CFG" > "$LOG" 2>&1 &
SB_PID=$!
trap 'kill "$SB_PID" 2>/dev/null || true' EXIT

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
