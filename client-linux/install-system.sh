#!/usr/bin/env bash
set -euo pipefail

# Privileged system setup for SkrepaTunnel on Linux (Ubuntu/Debian).
# Invoked automatically by .deb postinst (if SUDO_USER is known) or by GUI ("Настроить систему") via pkexec.

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run as root (sudo or pkexec): $0" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="/usr/lib/skrepatunnel"
DATA_DIR=""
APP_USER=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app-dir)  APP_DIR="$2"; shift 2 ;;
    --data-dir) DATA_DIR="$2"; shift 2 ;;
    --user)     APP_USER="$2"; shift 2 ;;
    *) shift ;;
  esac
done

if [[ -z "$APP_USER" ]]; then
  APP_USER="${SUDO_USER:-${PKEXEC_UID:+$(getent passwd "$PKEXEC_UID" | cut -d: -f1)}}"
fi
if [[ -z "$APP_USER" && -f /etc/skrepatunnel.conf ]]; then
  # Preserve previously configured user on .deb upgrades when SUDO_USER/PKEXEC_UID are cleared
  # shellcheck disable=SC1091
  source /etc/skrepatunnel.conf || true
fi

SKREPA_GROUP="_skrepa"
LIBEXEC_DIR="/usr/libexec/skrepatunnel"
RUNTIME_DIR="/var/lib/skrepatunnel"
CONF_FILE="/etc/skrepatunnel.conf"
SUDOERS_FILE="/etc/sudoers.d/skrepatunnel"
SERVICE_FILE="/etc/systemd/system/skrepatunnel-singbox.service"

SINGBOX_SRC="${APP_DIR}/bin/sing-box"
BUILDER_SRC="${APP_DIR}/skrepatunnel"
CTL_SRC="${SCRIPT_DIR}/skrepa-ctl"
[[ ! -f "$CTL_SRC" ]] && CTL_SRC="${APP_DIR}/scripts/skrepa-ctl"

if [[ ! -x "$SINGBOX_SRC" ]]; then
  echo "ERROR: sing-box binary not found at $SINGBOX_SRC" >&2
  exit 1
fi
if [[ ! -x "$BUILDER_SRC" ]]; then
  echo "ERROR: skrepatunnel binary not found at $BUILDER_SRC" >&2
  exit 1
fi
if [[ ! -f "$CTL_SRC" ]]; then
  echo "ERROR: skrepa-ctl script not found at $CTL_SRC" >&2
  exit 1
fi

echo "=== 1. Ensuring system group ${SKREPA_GROUP} ==="
if ! getent group "$SKREPA_GROUP" >/dev/null 2>&1; then
  groupadd --system "$SKREPA_GROUP"
fi

echo "=== 2. Installing root-owned helpers into ${LIBEXEC_DIR} ==="
mkdir -p "$LIBEXEC_DIR" "$RUNTIME_DIR"
chown root:root "$RUNTIME_DIR"
chmod 700 "$RUNTIME_DIR"

install -m 755 -o root -g root "$SINGBOX_SRC" "${LIBEXEC_DIR}/sing-box"
install -m 755 -o root -g root "$BUILDER_SRC" "${LIBEXEC_DIR}/skrepa-builder"
install -m 755 -o root -g root "$CTL_SRC" "${LIBEXEC_DIR}/skrepa-ctl"

echo "=== 3. Installing systemd service ==="
cat > "$SERVICE_FILE" <<EOF
[Unit]
Description=SkrepaTunnel sing-box VPN Engine
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
Group=${SKREPA_GROUP}
ExecStart=${LIBEXEC_DIR}/sing-box run -c ${RUNTIME_DIR}/client-config.json
Restart=on-failure
RestartSec=2
StandardOutput=append:/var/log/skrepatunnel-singbox.log
StandardError=append:/var/log/skrepatunnel-singbox.log
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF
chmod 644 "$SERVICE_FILE"
if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
  systemctl daemon-reload
fi

if [[ -n "$APP_USER" ]] && id "$APP_USER" >/dev/null 2>&1 && [[ "$APP_USER" != "root" ]]; then
  USER_HOME=$(getent passwd "$APP_USER" | cut -d: -f6)
  if [[ -z "$DATA_DIR" ]]; then
    DATA_DIR="${USER_HOME}/.config/skrepatunnel"
  fi

  echo "=== 4. Writing ${CONF_FILE} and scoped sudoers for ${APP_USER} ==="
  tmp_conf=$(mktemp /tmp/skrepatunnel.conf.XXXXXX)
  {
    printf '# SkrepaTunnel Linux helper configuration (managed by install-system.sh)\n'
    printf 'DATA_DIR=%q\n' "$DATA_DIR"
    printf 'APP_USER=%q\n' "$APP_USER"
  } > "$tmp_conf"
  install -m 644 -o root -g root "$tmp_conf" "$CONF_FILE"
  rm -f "$tmp_conf"

  tmp_sudo=$(mktemp /tmp/skrepatunnel.sudoers.XXXXXX)
  cat > "$tmp_sudo" <<EOF
# Allow SkrepaTunnel app (running as ${APP_USER}) to invoke only skrepa-ctl without password prompts
${APP_USER} ALL=(root) NOPASSWD: ${LIBEXEC_DIR}/skrepa-ctl
EOF
  if command -v visudo >/dev/null 2>&1; then
    if visudo -cf "$tmp_sudo" >/dev/null 2>&1; then
      install -m 440 -o root -g root "$tmp_sudo" "$SUDOERS_FILE"
      rm -f "$tmp_sudo"
    else
      echo "ERROR: visudo validation failed!" >&2
      rm -f "$tmp_sudo"
      exit 1
    fi
  else
    install -m 440 -o root -g root "$tmp_sudo" "$SUDOERS_FILE"
    rm -f "$tmp_sudo"
  fi
fi

echo "OK: SkrepaTunnel Linux system helper installed."
