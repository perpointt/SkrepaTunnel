#!/usr/bin/env bash
set -euo pipefail

# Safe non-TUN end-to-end test for ALL configured tenants and transports from macOS.
# Never modifies macOS network settings, DNS, routes, TUN interfaces, or PF Kill Switch.
# Starts an isolated sing-box process listening only on 127.0.0.1:10911+ and shuts it down on exit.
#
# Usage:
#   ./server-entry/test-tenants.sh [--speed]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SECRETS_DIR="${ROOT}/secrets"

CHECK_SPEED=0
if [[ "${1:-}" == "--speed" ]]; then
  CHECK_SPEED=1
fi

SINGBOX=""
for cand in /usr/local/libexec/skrepa-singbox /opt/homebrew/bin/sing-box; do
  if [[ -x "$cand" ]]; then
    SINGBOX="$cand"
    break
  fi
done
if [[ -z "$SINGBOX" ]]; then
  echo "ERROR: sing-box binary not found." >&2
  exit 1
fi

CFG="${SECRETS_DIR}/tenants-test.json"
MAP="${SECRETS_DIR}/tenants-test-map.json"
LOG="/tmp/skrepa-tenants-test-$$.log"

if [[ ! -f "$CFG" || ! -f "$MAP" ]]; then
  python3 "${SCRIPT_DIR}/manage-tenants.py" export-all
fi

"$SINGBOX" run -c "$CFG" > "$LOG" 2>&1 &
SB_PID=$!
trap 'kill "$SB_PID" 2>/dev/null || true; rm -f "$LOG"' EXIT

sleep 2
if ! kill -0 "$SB_PID" 2>/dev/null; then
  echo "ERROR: sing-box test instance exited early:" >&2
  cat "$LOG" >&2
  exit 1
fi

python3 - "$MAP" "$CHECK_SPEED" <<'PY'
import ipaddress, json, subprocess, sys

data = json.load(open(sys.argv[1]))
check_speed = sys.argv[2] == "1"
entries = data.get("entries", [])

tenant_ips = {}
failures = 0

def is_ip_literal(val: str) -> bool:
    try:
        ipaddress.ip_address(val)
        return True
    except ValueError:
        return False

for e in entries:
    tid = e["tenant_id"]
    name = e["name"]
    port = e["port"]
    expected = e.get("expected_server", "").strip()
    proto = e["protocol"]
    proxy = f"127.0.0.1:{port}"

    print(f"=== [{tid}] {name} (127.0.0.1:{port}) ===")
    try:
        ip = subprocess.check_output(
            ["curl", "-sS", "--max-time", "15", "--socks5-hostname", proxy, "https://api.ipify.org"],
            text=True,
            stderr=subprocess.STDOUT,
        ).strip()
        note = ""
        if expected and (proto == "vless_reality" or is_ip_literal(expected)):
            if ip == expected:
                note = " [MATCHES EXIT]"
            else:
                note = f" [MISMATCH expected {expected}]"
                failures += 1
        print(f"  Exit IP: {ip}{note}")
        tenant_ips.setdefault(tid, set()).add(ip)
    except subprocess.CalledProcessError as exc:
        print(f"  FAIL IP: {exc.output.strip()}")
        failures += 1
        continue

    for url in (
        "https://chatgpt.com/cdn-cgi/trace",
        "https://claude.ai/cdn-cgi/trace",
        "https://www.reddit.com/",
    ):
        try:
            out = subprocess.check_output(
                [
                    "curl", "-sS", "-o", "/dev/null", "-w", "%{http_code} %{time_total}s",
                    "--max-time", "15",
                    "-A", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
                    "--socks5-hostname", proxy, url,
                ],
                text=True,
                stderr=subprocess.STDOUT,
            ).strip()
            print(f"  {url} -> {out}")
        except subprocess.CalledProcessError as exc:
            print(f"  {url} -> ERR ({exc.output.strip()})")

    if check_speed:
        try:
            spd = subprocess.check_output(
                [
                    "curl", "-sS", "-o", "/dev/null", "-w", "%{speed_download} B/s (%{time_total}s)",
                    "--max-time", "25", "--socks5-hostname", proxy,
                    "https://speed.cloudflare.com/__down?bytes=5000000",
                ],
                text=True,
                stderr=subprocess.STDOUT,
            ).strip()
            print(f"  5MB speed -> {spd}")
        except subprocess.CalledProcessError as exc:
            print(f"  5MB speed -> ERR ({exc.output.strip()})")

print("")
print("=== Isolation Summary ===")
for tid, ips in tenant_ips.items():
    print(f"  tenant '{tid}': {sorted(ips)}")

if len(tenant_ips) >= 2:
    all_sets = list(tenant_ips.values())
    for i in range(len(all_sets)):
        for j in range(i + 1, len(all_sets)):
            if all_sets[i] & all_sets[j]:
                print("WARNING: Two tenants share an Exit IP! Check auth_user routing.", file=sys.stderr)
                failures += 1

sys.exit(1 if failures else 0)
PY
