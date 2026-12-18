#!/usr/bin/env bash
set -euo pipefail

# Cleanly removes all SkrepaTunnel system components from macOS.
# Run: sudo ./client-mac/uninstall-system.sh

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run with sudo:"
  echo "  sudo $0"
  exit 1
fi

if [[ -x /usr/local/libexec/skrepa-ctl ]]; then
  /usr/local/libexec/skrepa-ctl emergency-off || true
fi

launchctl bootout system/local.skrepatunnel.singbox 2>/dev/null || true
launchctl bootout system/local.skrepatunnel.boot 2>/dev/null || true

rm -f /Library/LaunchDaemons/local.skrepatunnel.singbox.plist
rm -f /Library/LaunchDaemons/local.skrepatunnel.boot.plist
rm -f /usr/local/libexec/skrepa-ctl
rm -f /usr/local/libexec/skrepa-singbox
rm -f /etc/sudoers.d/skrepatunnel
rm -f /etc/pf.anchors/local.skrepatunnel
rm -f /var/db/skrepatunnel.*

if [[ -f /etc/pf.conf.skrepatunnel.bak ]]; then
  cp /etc/pf.conf.skrepatunnel.bak /etc/pf.conf
  rm -f /etc/pf.conf.skrepatunnel.bak
  echo "Restored original /etc/pf.conf"
fi

echo "SkrepaTunnel system helper completely removed."
