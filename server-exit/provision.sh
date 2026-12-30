#!/usr/bin/env bash
set -euo pipefail

# One-command provisioning of a new VLESS+REALITY Exit VPS from macOS.
# Deploys sing-box on the remote VPS, retrieves its public client parameters (never prints secrets),
# registers the tenant in secrets/tenants.json, and generates Entry VPS credentials in secrets/server-secrets.json.
#
# Usage:
#   ./server-exit/provision.sh <tenant-id> <user@host> [options]
#
# Options:
#   --name "Display Name"   Human-readable label for client profiles (default: <tenant-id>)
#   --sni www.microsoft.com REALITY handshake SNI (default: www.microsoft.com)
#   --port 443              TCP port on Exit VPS (default: 443)
#   --lock-to-entry         Restrict Exit VPS port in UFW strictly to Entry VPS IP from secrets/infra.env
#   --skip-hardening        Do not modify SSH/fail2ban on the Exit VPS (useful on shared servers)
#   --no-direct-link        Do not include a direct (non-Entry) REALITY profile in client links
#   --force-rotate          Regenerate UUID / REALITY keypair / short_id if already installed
#
# Next step after provisioning:
#   ./server-entry/sync.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SECRETS_DIR="${ROOT}/secrets"

usage() {
  sed -n '3,22p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

if [[ $# -lt 2 ]]; then
  usage
fi

TENANT_ID="$1"
SSH_TARGET="$2"
shift 2

if [[ ! "$TENANT_ID" =~ ^[a-z0-9][a-z0-9_-]{0,31}$ ]]; then
  echo "ERROR: tenant-id must match ^[a-z0-9][a-z0-9_-]{0,31}$ (got: '${TENANT_ID}')" >&2
  exit 1
fi

DISPLAY_NAME="$TENANT_ID"
SNI="www.microsoft.com"
LISTEN_PORT="443"
LOCK_TO_ENTRY=0
SKIP_HARDENING=0
DIRECT_LINK=1
FORCE_ROTATE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --name) DISPLAY_NAME="${2:?missing value for --name}"; shift 2 ;;
    --sni) SNI="${2:?missing value for --sni}"; shift 2 ;;
    --port) LISTEN_PORT="${2:?missing value for --port}"; shift 2 ;;
    --lock-to-entry) LOCK_TO_ENTRY=1; DIRECT_LINK=0; shift ;;
    --skip-hardening) SKIP_HARDENING=1; shift ;;
    --no-direct-link) DIRECT_LINK=0; shift ;;
    --force-rotate) FORCE_ROTATE=1; shift ;;
    -h|--help) usage ;;
    *) echo "ERROR: Unknown option: $1" >&2; usage ;;
  esac
done

mkdir -p "$SECRETS_DIR"
chmod 700 "$SECRETS_DIR"

LOCK_TO_ENTRY_IP=""
if [[ "$LOCK_TO_ENTRY" == "1" ]]; then
  if [[ ! -f "${SECRETS_DIR}/infra.env" ]]; then
    echo "ERROR: --lock-to-entry requires secrets/infra.env with ENTRY_HOST" >&2
    exit 1
  fi
  # shellcheck disable=SC1090
  source "${SECRETS_DIR}/infra.env"
  LOCK_TO_ENTRY_IP="${ENTRY_HOST:?ENTRY_HOST is empty in secrets/infra.env}"
fi

# Ensure local secrets are migrated to multi-tenant format before adding a tenant
python3 "${ROOT}/server-entry/manage-tenants.py" migrate

SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new)
REMOTE_SCRIPT="/tmp/skrepa-setup-exit-$$.sh"
TMP_INFO=$(mktemp)
chmod 600 "$TMP_INFO"
trap 'rm -f "$TMP_INFO"' EXIT

echo "=== 1. Uploading and running setup-exit-reality.sh on ${SSH_TARGET} ==="
ssh "${SSH_OPTS[@]}" "${SSH_TARGET}" "umask 077 && cat > $(printf '%q' "${REMOTE_SCRIPT}")" < "${SCRIPT_DIR}/setup-exit-reality.sh"

# Run remote setup with properly shell-escaped env vars and clean up temporary script even on failure
REMOTE_CMD="SNI=$(printf '%q' "${SNI}") LISTEN_PORT=$(printf '%q' "${LISTEN_PORT}") LOCK_TO_ENTRY_IP=$(printf '%q' "${LOCK_TO_ENTRY_IP}") SKIP_HARDENING=$(printf '%q' "${SKIP_HARDENING}") FORCE_ROTATE=$(printf '%q' "${FORCE_ROTATE}") bash $(printf '%q' "${REMOTE_SCRIPT}"); rc=\$?; rm -f $(printf '%q' "${REMOTE_SCRIPT}"); exit \$rc"
ssh "${SSH_OPTS[@]}" "${SSH_TARGET}" "$REMOTE_CMD"

echo "=== 2. Fetching Exit client metadata (no private key) ==="
scp -q "${SSH_OPTS[@]}" "${SSH_TARGET}:/etc/sing-box/exit-client-info.json" "$TMP_INFO"
chmod 600 "$TMP_INFO"

# Fallback server address from SSH_TARGET if auto-detection on VPS returned empty
SSH_HOST="${SSH_TARGET#*@}"
UPSERT_ARGS=(
  upsert-exit
  --id "$TENANT_ID"
  --name "$DISPLAY_NAME"
  --exit-json "$TMP_INFO"
  --fallback-server "$SSH_HOST"
)
if [[ "$DIRECT_LINK" == "0" ]]; then
  UPSERT_ARGS+=(--no-direct-link)
fi

echo "=== 3. Registering tenant '${TENANT_ID}' in secrets/tenants.json ==="
python3 "${ROOT}/server-entry/manage-tenants.py" "${UPSERT_ARGS[@]}"

echo ""
echo "DONE: Exit VPS for '${TENANT_ID}' (${DISPLAY_NAME}) is provisioned and saved."
echo "Next step: run './server-entry/sync.sh --test' to update Entry VPS and generate client links."
