#!/usr/bin/env bash
set -euo pipefail

ROOT="${SKREPA_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
CTL="/usr/local/libexec/skrepa-ctl"
REPORT="$ROOT/reports/acceptance-test.txt"
EXPECTED_IP="${1:-}"
if [[ -z "$EXPECTED_IP" && -f "$ROOT/secrets/exit-proxy.txt" ]]; then
  EXPECTED_IP=$(cut -d: -f1 "$ROOT/secrets/exit-proxy.txt" | tr -d '\r\n')
fi
if [[ -z "$EXPECTED_IP" ]]; then
  echo "Usage: $0 <EXPECTED_EXIT_IP> (or place host:port:user:pass in secrets/exit-proxy.txt)" >&2
  exit 1
fi

mkdir -p "$(dirname "$REPORT")"
: > "$REPORT"

log() {
  echo "$@" | tee -a "$REPORT"
}

safety_recover() {
  echo "" | tee -a "$REPORT"
  echo "!!! Safety trap triggered — disabling PF Kill Switch so Mac internet stays safe !!!" | tee -a "$REPORT"
  sudo -n "$CTL" killswitch-off >/dev/null 2>&1 || true
}
trap safety_recover ERR

log "=== SkrepaTunnel Acceptance Test ($(date)) ==="

log ""
log "--- 1. Baseline (VPN ON, Kill Switch OFF) ---"
sudo -n "$CTL" killswitch-off >/dev/null
sudo -n "$CTL" start | tee -a "$REPORT"
STATUS1=$(sudo -n "$CTL" status)
log "Status: $STATUS1"
IP1=$(curl -fsS --max-time 10 https://api.ipify.org)
RU1=$(curl -sS -o /dev/null -w "%{http_code}" --max-time 10 https://ya.ru)
log "VPN Exit IP: $IP1 (expected $EXPECTED_IP)"
log "RU direct (ya.ru): HTTP $RU1"
[[ "$IP1" == "$EXPECTED_IP" ]]

log ""
log "--- 2. PF Kill Switch ON + VPN ON ---"
sudo -n "$CTL" killswitch-on | tee -a "$REPORT"
STATUS2=$(sudo -n "$CTL" status)
log "Status: $STATUS2"
IP2=$(curl -fsS --max-time 10 https://api.ipify.org)
GPT2=$(curl -sS -o /dev/null -w "%{http_code}" --max-time 10 https://chatgpt.com/cdn-cgi/trace)
RU2=$(curl -sS -o /dev/null -w "%{http_code}" --max-time 10 https://ya.ru)
LO2=$(curl -sS -o /dev/null -w "%{http_code}" --max-time 3 http://127.0.0.1:9090/version)
log "VPN Exit IP under KS: $IP2"
log "chatgpt.com under KS: HTTP $GPT2"
log "ya.ru direct under KS: HTTP $RU2"
log "localhost Clash API under KS: HTTP $LO2"
[[ "$IP2" == "$EXPECTED_IP" ]]

log ""
log "--- 3. Leak Test (VPN OFF + PF Kill Switch ON) ---"
sudo -n "$CTL" stop | tee -a "$REPORT"
sleep 2
STATUS3=$(sudo -n "$CTL" status)
log "Status: $STATUS3"

# Temporarily suspend ERR trap because non-zero exit codes here mean PASS (blocked by PF!)
ROUTER_DNS=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("direct_dns") or "")' "$STATUS3" 2>/dev/null || true)
[[ -z "$ROUTER_DNS" ]] && ROUTER_DNS="1.1.1.1"
trap - ERR
set +e
curl -sS --max-time 4 https://api.ipify.org >/dev/null 2>&1
RC_IP=$?
curl -sS --max-time 4 https://ya.ru -o /dev/null 2>&1
RC_RU=$?
LEAK_DNS=$(dig +short +time=2 +tries=1 "@${ROUTER_DNS}" claude.ai 2>&1)
RC_DNS=$?
set -e
trap safety_recover ERR

log "External IP attempt (must fail): rc=$RC_IP"
log "Direct RU attempt (must fail):   rc=$RC_RU"
log "Router DNS attempt (must fail):  rc=$RC_DNS output=$(echo "$LEAK_DNS" | tr '\n' ' ')"
if [[ "$RC_IP" -eq 0 || "$RC_RU" -eq 0 ]]; then
  log "FAIL: Traffic leaked while Kill Switch was ON!"
  exit 1
fi
if [[ "$RC_DNS" -eq 0 && "$LEAK_DNS" =~ [0-9]+\.[0-9]+\.[0-9]+\.[0-9]+ ]]; then
  log "FAIL: DNS leaked to router while Kill Switch was ON!"
  exit 1
fi
log "PASS: Zero IP and zero DNS leaks while VPN OFF + Kill Switch ON"

log ""
log "--- 4. Reconnect Stability under Kill Switch (5 cold restarts + 20 fresh IP checks) ---"
RESTART_OK=0
for i in 1 2 3 4 5; do
  sudo -n "$CTL" start >/dev/null
  rip=$(curl -fsS --max-time 10 https://api.ipify.org)
  log "  Cold restart #$i -> IP: $rip"
  [[ "$rip" == "$EXPECTED_IP" ]] && RESTART_OK=$((RESTART_OK + 1))
  if [[ "$i" -lt 5 ]]; then
    sudo -n "$CTL" stop >/dev/null
  fi
done

FRESH_OK=0
for i in $(seq 1 20); do
  fip=$(curl -fsS --no-keepalive --max-time 10 https://api.ipify.org)
  if [[ "$fip" == "$EXPECTED_IP" ]]; then
    FRESH_OK=$((FRESH_OK + 1))
  else
    log "  Check #$i MISMATCH: $fip"
  fi
done
log "Cold restarts matched: ${RESTART_OK}/5"
log "20 fresh connections matched: ${FRESH_OK}/20"
[[ "$RESTART_OK" -eq 5 && "$FRESH_OK" -eq 20 ]]

log ""
log "--- 5. Clean Recovery (Kill Switch OFF + VPN OFF -> Normal Beeline Direct) ---"
sudo -n "$CTL" killswitch-off | tee -a "$REPORT"
sudo -n "$CTL" stop | tee -a "$REPORT"
sleep 1
DIRECT_IP=$(curl -fsS --max-time 10 https://api.ipify.org)
log "Direct ISP IP (VPN OFF, KS OFF): $DIRECT_IP"
[[ -n "$DIRECT_IP" && "$DIRECT_IP" != "$EXPECTED_IP" ]]

log ""
log "--- 6. Restoring working VPN ON state (Kill Switch OFF until user toggles) ---"
sudo -n "$CTL" start | tee -a "$REPORT"
FINAL_IP=$(curl -fsS --max-time 10 https://api.ipify.org)
log "Final VPN IP: $FINAL_IP"
[[ "$FINAL_IP" == "$EXPECTED_IP" ]]

trap - ERR
log ""
log "=== ALL ACCEPTANCE TESTS PASSED ==="
