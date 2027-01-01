#!/usr/bin/env bash
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run with sudo: sudo $0" >&2
  exit 1
fi

LIBEXEC_DIR="/usr/libexec/skrepatunnel"

if [[ -x "${LIBEXEC_DIR}/skrepa-ctl" ]]; then
  "${LIBEXEC_DIR}/skrepa-ctl" emergency-off || true
fi

rm -f /etc/systemd/system/skrepatunnel-singbox.service
if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
  systemctl daemon-reload || true
fi

rm -f /etc/sudoers.d/skrepatunnel /etc/skrepatunnel.conf /var/log/skrepatunnel-singbox.log
rm -rf "$LIBEXEC_DIR" /var/lib/skrepatunnel

echo "OK: SkrepaTunnel Linux system helper uninstalled."
