#!/usr/bin/env bash
set -euo pipefail

# One-command Entry VPS synchronization from macOS:
#   1. Ensures secrets/tenants.json & secrets/server-secrets.json are in sync (auto-migrates legacy format).
#   2. Uploads temporary secrets to Entry VPS, runs deploy-singbox.sh (--singbox-only by default, atomic + auto-rollback).
#   3. Refreshes secrets/entry-backup.tar.gz.
#   4. Exports per-tenant client link files to secrets/clients/<tenant-id>-links.txt and builds non-TUN test config.
#   5. Optionally runs end-to-end non-TUN verification across all tenants (--test).
#
# Usage:
#   ./server-entry/sync.sh [--full] [--test]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SECRETS_DIR="${ROOT}/secrets"

FULL_DEPLOY=0
RUN_TEST=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --full) FULL_DEPLOY=1; shift ;;
    --test) RUN_TEST=1; shift ;;
    -h|--help)
      sed -n '3,13p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "ERROR: Unknown option: $1" >&2; exit 1 ;;
  esac
done

if [[ ! -f "${SECRETS_DIR}/infra.env" ]]; then
  echo "ERROR: ${SECRETS_DIR}/infra.env not found." >&2
  exit 1
fi

# shellcheck disable=SC1090
source "${SECRETS_DIR}/infra.env"
ENTRY_USER="${ENTRY_USER:-root}"
SSH_TARGET="${ENTRY_USER}@${ENTRY_HOST:?ENTRY_HOST missing in secrets/infra.env}"
DOMAIN_DIRECT="${DOMAIN_DIRECT:?DOMAIN_DIRECT missing in secrets/infra.env}"
DOMAIN_CDN="${DOMAIN_CDN:?DOMAIN_CDN missing in secrets/infra.env}"

echo "=== 1. Validate local tenant inventory ==="
python3 "${SCRIPT_DIR}/manage-tenants.py" migrate
python3 "${SCRIPT_DIR}/manage-tenants.py" list

SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new)
REMOTE_SCRIPT="/tmp/skrepa-deploy-singbox-$$.sh"

echo ""
echo "=== 2. Syncing Entry VPS (${SSH_TARGET}) ==="
# Upload temporary secret files with mode 0600 from creation (no 0644 window)
ssh "${SSH_OPTS[@]}" "${SSH_TARGET}" "umask 077 && cat > /root/.tenants.json" < "${SECRETS_DIR}/tenants.json"
ssh "${SSH_OPTS[@]}" "${SSH_TARGET}" "umask 077 && cat > /root/.server-secrets.json" < "${SECRETS_DIR}/server-secrets.json"
ssh "${SSH_OPTS[@]}" "${SSH_TARGET}" "umask 077 && cat > $(printf '%q' "${REMOTE_SCRIPT}")" < "${SCRIPT_DIR}/deploy-singbox.sh"

DEPLOY_FLAG="--singbox-only"
if [[ "$FULL_DEPLOY" == "1" ]]; then
  DEPLOY_FLAG=""
fi

REMOTE_CMD="bash $(printf '%q' "${REMOTE_SCRIPT}") ${DEPLOY_FLAG} $(printf '%q' "${DOMAIN_DIRECT}") $(printf '%q' "${DOMAIN_CDN}"); rc=\$?; rm -f $(printf '%q' "${REMOTE_SCRIPT}") /root/.tenants.json /root/.server-secrets.json; exit \$rc"

set +e
ssh "${SSH_OPTS[@]}" "${SSH_TARGET}" "$REMOTE_CMD"
SSH_RC=$?
set -e

if [[ "$SSH_RC" -eq 255 ]]; then
  echo "INFO: SSH dropped during sing-box restart (likely running over the VPN tunnel); waiting to reconnect..."
  RECONNECTED=0
  for attempt in 1 2 3 4 5; do
    sleep 4
    if ssh "${SSH_OPTS[@]}" "${SSH_TARGET}" \
      "rm -f '${REMOTE_SCRIPT}' /root/.tenants.json /root/.server-secrets.json && systemctl is-active nginx vpn-porthop sing-box"; then
      RECONNECTED=1
      break
    fi
    echo "INFO: Reconnect attempt ${attempt}/5 failed, retrying..."
  done
  if [[ "$RECONNECTED" != "1" ]]; then
    echo "ERROR: Could not reconnect to ${SSH_TARGET} after sing-box restart." >&2
    exit 1
  fi
elif [[ "$SSH_RC" -ne 0 ]]; then
  echo "ERROR: Remote deploy failed with exit code ${SSH_RC}" >&2
  exit "$SSH_RC"
fi

echo ""
echo "=== 3. Refreshing Entry VPS config backup ==="
ssh "${SSH_OPTS[@]}" "${SSH_TARGET}" \
  "tar -czf - /etc/sing-box/config.json /etc/nginx/nginx.conf /etc/nginx/sites-available/vpn-entry.conf /etc/nftables-hy2.nft /etc/systemd/system/sing-box.service /etc/systemd/system/vpn-porthop.service 2>/dev/null" \
  > "${SECRETS_DIR}/entry-backup.tar.gz.tmp"
chmod 600 "${SECRETS_DIR}/entry-backup.tar.gz.tmp"
mv "${SECRETS_DIR}/entry-backup.tar.gz.tmp" "${SECRETS_DIR}/entry-backup.tar.gz"
echo "OK: Saved secrets/entry-backup.tar.gz (chmod 600)"

echo ""
echo "=== 4. Exporting per-tenant client links & non-TUN test config ==="
python3 "${SCRIPT_DIR}/manage-tenants.py" export-all

if [[ "$RUN_TEST" == "1" ]]; then
  echo ""
  echo "=== 5. Running non-TUN end-to-end verification ==="
  bash "${SCRIPT_DIR}/test-tenants.sh"
fi
