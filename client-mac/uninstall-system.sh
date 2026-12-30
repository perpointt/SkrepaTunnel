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
rm -f /usr/local/libexec/skrepa-builder
rm -f /usr/local/libexec/skrepa-update-rulesets
rm -f /usr/local/libexec/skrepa-test-transports
rm -f /etc/skrepatunnel.conf
rm -f /etc/sudoers.d/skrepatunnel
rm -f /etc/pf.anchors/local.skrepatunnel
rm -rf /var/db/skrepatunnel /var/db/skrepatunnel.*

# Remove only our anchor lines from /etc/pf.conf (preserves any macOS OS updates to /etc/pf.conf)
if grep -q 'anchor "local.skrepatunnel"' /etc/pf.conf 2>/dev/null; then
  tmp_pfconf=$(mktemp /tmp/pf.conf.uninst.XXXXXX)
  grep -v -F '# SkrepaTunnel Kill Switch anchor' /etc/pf.conf | grep -v -F 'anchor "local.skrepatunnel"' > "$tmp_pfconf"
  if pfctl -nf "$tmp_pfconf" >/dev/null 2>&1; then
    install -m 644 -o root -g wheel "$tmp_pfconf" /etc/pf.conf
    pfctl -f /etc/pf.conf 2>/dev/null || true
    echo "Removed SkrepaTunnel anchor from /etc/pf.conf"
  fi
  rm -f "$tmp_pfconf"
fi
rm -f /etc/pf.conf.skrepatunnel.bak

if dscl . -read /Groups/_skrepa >/dev/null 2>&1; then
  dscl . -delete /Groups/_skrepa 2>/dev/null || true
fi

echo "SkrepaTunnel system helper completely removed."
