#!/usr/bin/env bash
set -euo pipefail

CREDS_FILE="/root/.exit-proxy.cred"
if [[ ! -f "$CREDS_FILE" ]]; then
  echo "ERROR: credentials file missing" >&2
  exit 1
fi

IFS=':' read -r HOST PORT USER PASS < <(tr -d '\r\n' < "$CREDS_FILE"; echo)

echo "=== 1. Protocol detection ==="
ACTIVE_FLAG=""
ACTIVE_URL=""

if out=$(curl -sS --max-time 10 --socks5-hostname "${HOST}:${PORT}" --proxy-user "${USER}:${PASS}" "https://api.ipify.org" 2>&1); then
  echo "OK [socks5h on $PORT] -> $out"
  ACTIVE_FLAG="--socks5-hostname"
  ACTIVE_URL="${HOST}:${PORT}"
else
  echo "FAIL [socks5h on $PORT] -> $out"
fi

if out=$(curl -sS --max-time 10 -x "http://${HOST}:${PORT}" --proxy-user "${USER}:${PASS}" "https://api.ipify.org" 2>&1); then
  echo "OK [http on $PORT] -> $out"
  if [[ -z "$ACTIVE_FLAG" ]]; then
    ACTIVE_FLAG="-x"
    ACTIVE_URL="http://${HOST}:${PORT}"
  fi
else
  echo "FAIL [http on $PORT] -> $out"
fi

if [[ "$PORT" == "12323" ]]; then
  if out=$(curl -sS --max-time 10 --socks5-hostname "${HOST}:12324" --proxy-user "${USER}:${PASS}" "https://api.ipify.org" 2>&1); then
    echo "OK [socks5h on 12324] -> $out"
    ACTIVE_FLAG="--socks5-hostname"
    ACTIVE_URL="${HOST}:12324"
  else
    echo "FAIL [socks5h on 12324] -> $out"
  fi
fi

if [[ -z "$ACTIVE_FLAG" ]]; then
  echo "ERROR: No working proxy protocol found!" >&2
  exit 1
fi

echo ""
echo "=== 2. Selected transport: $ACTIVE_FLAG $ACTIVE_URL ==="

echo "--- ipinfo.io ---"
curl -sS --max-time 10 $ACTIVE_FLAG "$ACTIVE_URL" --proxy-user "${USER}:${PASS}" "https://ipinfo.io/json"
echo ""

echo "--- ip-api.com (hosting/proxy/isp check) ---"
curl -sS --max-time 10 $ACTIVE_FLAG "$ACTIVE_URL" --proxy-user "${USER}:${PASS}" "http://ip-api.com/json/?fields=status,country,regionName,city,isp,org,as,hosting,proxy,mobile,query"
echo ""

echo ""
echo "=== 3. Target sites check ==="
for site in \
  "https://chatgpt.com/cdn-cgi/trace" \
  "https://claude.ai/cdn-cgi/trace" \
  "https://www.reddit.com/" \
  "https://bogdanovmedia.ru/check"; do
  code=$(curl -sS -o /dev/null -w "%{http_code} time=%{time_total}s" --max-time 15 -A "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36" $ACTIVE_FLAG "$ACTIVE_URL" --proxy-user "${USER}:${PASS}" "$site" || echo "ERR")
  echo "$site -> $code"
done

echo ""
echo "=== 4. Download speed test (10 MB via Cloudflare) ==="
curl -sS -o /dev/null -w "speed=%{speed_download} B/s time=%{time_total}s code=%{http_code}\n" --max-time 25 $ACTIVE_FLAG "$ACTIVE_URL" --proxy-user "${USER}:${PASS}" "https://speed.cloudflare.com/__down?bytes=10000000"
