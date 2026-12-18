#!/usr/bin/env bash
set -euo pipefail

# Privileged system setup for SkrepaTunnel on macOS (zero Python / zero Homebrew required).
# Invoked automatically by SkrepaTunnel.app ("Настроить систему") OR manually via:
#   sudo ./client-mac/install-system.sh

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run with sudo: sudo $0" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_BUNDLE=""
DATA_DIR=""
APP_USER=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app-bundle) APP_BUNDLE="$2"; shift 2 ;;
    --data-dir)   DATA_DIR="$2"; shift 2 ;;
    --user)       APP_USER="$2"; shift 2 ;;
    *) shift ;;
  esac
done

# Detect defaults when invoked directly from repo
if [[ -z "$APP_USER" ]]; then
  APP_USER="${SUDO_USER:-$(stat -f%Su "$SCRIPT_DIR")}"
fi

USER_HOME=$(dscl . -read "/Users/${APP_USER}" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || echo "/Users/${APP_USER}")

if [[ -z "$DATA_DIR" ]]; then
  DATA_DIR="${USER_HOME}/Library/Application Support/SkrepaTunnel"
fi

# Resolve source app bundle (either passed via --app-bundle or built in repo)
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INSTALLED_APP="/Applications/SkrepaTunnel.app"

if [[ -z "$APP_BUNDLE" ]]; then
  if [[ -d "$REPO_ROOT/app-macos/build/SkrepaTunnel.app" ]]; then
    rm -rf "$INSTALLED_APP"
    cp -R "$REPO_ROOT/app-macos/build/SkrepaTunnel.app" "$INSTALLED_APP"
    chown -R "${APP_USER}:staff" "$INSTALLED_APP"
    xattr -dr com.apple.quarantine "$INSTALLED_APP" 2>/dev/null || true
    APP_BUNDLE="$INSTALLED_APP"
  elif [[ -d "$INSTALLED_APP" ]]; then
    APP_BUNDLE="$INSTALLED_APP"
  fi
fi

if [[ -z "$APP_BUNDLE" || ! -d "$APP_BUNDLE" ]]; then
  echo "ERROR: SkrepaTunnel.app bundle not found." >&2
  exit 1
fi

SKREPA_GROUP="_skrepa"
CTL_SRC="${SCRIPT_DIR}/skrepa-ctl"
CTL_DST="/usr/local/libexec/skrepa-ctl"
SINGBOX_DST="/usr/local/libexec/skrepa-singbox"

SINGBOX_SRC="${APP_BUNDLE}/Contents/Resources/bin/sing-box"
if [[ ! -x "$SINGBOX_SRC" && -x "/opt/homebrew/bin/sing-box" ]]; then
  SINGBOX_SRC="/opt/homebrew/bin/sing-box"
fi
if [[ ! -x "$SINGBOX_SRC" ]]; then
  echo "ERROR: sing-box binary not found inside bundle or Homebrew." >&2
  exit 1
fi

APP_BIN="${APP_BUNDLE}/Contents/MacOS/SkrepaTunnel"
UPDATER_PATH="${APP_BUNDLE}/Contents/Resources/scripts/update-rulesets.sh"
TEST_PATH="${APP_BUNDLE}/Contents/Resources/scripts/test-transports.sh"
CLIENT_CFG="${DATA_DIR}/secrets/client-config.json"

SINGBOX_PLIST="/Library/LaunchDaemons/local.skrepatunnel.singbox.plist"
BOOT_PLIST="/Library/LaunchDaemons/local.skrepatunnel.boot.plist"

PF_ANCHOR="local.skrepatunnel"
PF_ANCHOR_FILE="/etc/pf.anchors/${PF_ANCHOR}"
SUDOERS_FILE="/etc/sudoers.d/skrepatunnel"

echo "=== 1. Creating system group ${SKREPA_GROUP} (if needed) ==="
if dscl . -read "/Groups/${SKREPA_GROUP}" >/dev/null 2>&1; then
  GID_VAL=$(dscl . -read "/Groups/${SKREPA_GROUP}" PrimaryGroupID | awk '{print $2}')
  echo "Group ${SKREPA_GROUP} already exists (GID ${GID_VAL})"
else
  GID_VAL=""
  for g in $(seq 450 499); do
    if ! dscl . -search /Groups PrimaryGroupID "$g" | grep -q "$g"; then
      GID_VAL="$g"
      break
    fi
  done
  if [[ -z "$GID_VAL" ]]; then
    echo "ERROR: Could not find a free system GID in 450..499" >&2
    exit 1
  fi
  dscl . -create "/Groups/${SKREPA_GROUP}"
  dscl . -create "/Groups/${SKREPA_GROUP}" PrimaryGroupID "$GID_VAL"
  dscl . -create "/Groups/${SKREPA_GROUP}" RealName "SkrepaTunnel VPN Group"
  echo "Created group ${SKREPA_GROUP} with GID ${GID_VAL}"
fi

echo "=== 2. Installing ${SINGBOX_DST} and ${CTL_DST} ==="
mkdir -p /usr/local/libexec
install -m 755 -o root -g wheel "$SINGBOX_SRC" "$SINGBOX_DST"

tmp_ctl=$(mktemp /tmp/skrepa-ctl.XXXXXX)
sed \
  -e "s|__SKREPA_DATA_DIR__|${DATA_DIR}|g" \
  -e "s|__SKREPA_USER__|${APP_USER}|g" \
  -e "s|__SKREPA_APP_BIN__|${APP_BIN}|g" \
  -e "s|__SKREPA_UPDATER__|${UPDATER_PATH}|g" \
  -e "s|__SKREPA_TEST_SCRIPT__|${TEST_PATH}|g" \
  "$CTL_SRC" > "$tmp_ctl"
install -m 755 -o root -g wheel "$tmp_ctl" "$CTL_DST"
rm -f "$tmp_ctl"

echo "=== 3. Installing LaunchDaemons (stopped by default) ==="
cat > "$SINGBOX_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>local.skrepatunnel.singbox</string>
  <key>ProgramArguments</key>
  <array>
    <string>${SINGBOX_DST}</string>
    <string>run</string>
    <string>-c</string>
    <string>${CLIENT_CFG}</string>
  </array>
  <key>UserName</key>
  <string>root</string>
  <key>GroupName</key>
  <string>${SKREPA_GROUP}</string>
  <key>RunAtLoad</key>
  <false/>
  <key>KeepAlive</key>
  <dict>
    <key>PathState</key>
    <dict>
      <key>/var/db/skrepatunnel.vpn-enabled</key>
      <true/>
    </dict>
  </dict>
  <key>ThrottleInterval</key>
  <integer>1</integer>
  <key>StandardOutPath</key>
  <string>/var/log/skrepatunnel-singbox.log</string>
  <key>StandardErrorPath</key>
  <string>/var/log/skrepatunnel-singbox.log</string>
</dict>
</plist>
EOF
chown root:wheel "$SINGBOX_PLIST"
chmod 644 "$SINGBOX_PLIST"

cat > "$BOOT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>local.skrepatunnel.boot</string>
  <key>ProgramArguments</key>
  <array>
    <string>${CTL_DST}</string>
    <string>boot-restore</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardOutPath</key>
  <string>/var/log/skrepatunnel-boot.log</string>
  <key>StandardErrorPath</key>
  <string>/var/log/skrepatunnel-boot.log</string>
</dict>
</plist>
EOF
chown root:wheel "$BOOT_PLIST"
chmod 644 "$BOOT_PLIST"

echo "=== 4. Registering empty PF anchor ${PF_ANCHOR} (Kill Switch stays OFF) ==="
mkdir -p /etc/pf.anchors
if [[ ! -f "$PF_ANCHOR_FILE" ]]; then
  echo "# SkrepaTunnel PF anchor (inactive)" > "$PF_ANCHOR_FILE"
  chown root:wheel "$PF_ANCHOR_FILE"
  chmod 644 "$PF_ANCHOR_FILE"
fi

if [[ ! -f /etc/pf.conf.skrepatunnel.bak ]]; then
  cp /etc/pf.conf /etc/pf.conf.skrepatunnel.bak
fi

if ! grep -q "anchor \"${PF_ANCHOR}\"" /etc/pf.conf; then
  tmp_pfconf=$(mktemp /tmp/pf.conf.XXXXXX)
  cp /etc/pf.conf "$tmp_pfconf"
  printf '\n# SkrepaTunnel Kill Switch anchor\nanchor "%s"\n' "$PF_ANCHOR" >> "$tmp_pfconf"
  if pfctl -nf "$tmp_pfconf" >/dev/null 2>&1; then
    install -m 644 -o root -g wheel "$tmp_pfconf" /etc/pf.conf
    rm -f "$tmp_pfconf"
  else
    echo "ERROR: Modified /etc/pf.conf failed syntax check!" >&2
    rm -f "$tmp_pfconf"
    exit 1
  fi
fi

echo "=== 5. Installing scoped sudoers rule for ${APP_USER} ==="
tmp_sudo=$(mktemp /tmp/skrepatunnel.sudoers.XXXXXX)
cat > "$tmp_sudo" <<EOF
# Allow SkrepaTunnel macOS app (running as ${APP_USER}) to invoke only skrepa-ctl without password prompts
${APP_USER} ALL=(root) NOPASSWD: ${CTL_DST}
EOF
if visudo -cf "$tmp_sudo" >/dev/null 2>&1; then
  install -m 440 -o root -g wheel "$tmp_sudo" "$SUDOERS_FILE"
  rm -f "$tmp_sudo"
else
  echo "ERROR: visudo validation failed!" >&2
  rm -f "$tmp_sudo"
  exit 1
fi

echo "=== 6. Ensuring clean initial state (VPN OFF, Kill Switch OFF) ==="
"$CTL_DST" emergency-off

echo "OK: SkrepaTunnel system components installed."
