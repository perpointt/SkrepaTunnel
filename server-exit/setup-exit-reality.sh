#!/usr/bin/env bash
set -euo pipefail

# Idempotent deployment of sing-box 1.14.x Exit VPS (VLESS + REALITY, xtls-rprx-vision).
# Safe for servers that already run non-VPN services (never runs `ufw reset` and refuses to overwrite
# a non-sing-box process listening on LISTEN_PORT).
#
# Environment variables (all optional):
#   SINGBOX_VER=1.14.4
#   SNI=www.microsoft.com
#   LISTEN_PORT=443
#   LOCK_TO_ENTRY_IP=""    # If set, allow LISTEN_PORT/tcp in UFW only from this IPv4/IPv6
#   SKIP_HARDENING=0       # Set to 1 to skip SSH/fail2ban changes on shared servers
#   FORCE_ROTATE=0         # Set to 1 to regenerate UUID / Reality keypair / short_id

SINGBOX_VER="${SINGBOX_VER:-1.14.4}"
SNI="${SNI:-www.microsoft.com}"
LISTEN_PORT="${LISTEN_PORT:-443}"
LOCK_TO_ENTRY_IP="${LOCK_TO_ENTRY_IP:-}"
SKIP_HARDENING="${SKIP_HARDENING:-0}"
FORCE_ROTATE="${FORCE_ROTATE:-0}"

export DEBIAN_FRONTEND=noninteractive

echo "=== 1. Pre-flight port & architecture checks ==="
ARCH_RAW=$(uname -m)
case "$ARCH_RAW" in
  x86_64)  ARCH="amd64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *) echo "ERROR: Unsupported architecture: ${ARCH_RAW}" >&2; exit 1 ;;
esac
echo "Architecture: linux-${ARCH}, target port: ${LISTEN_PORT}/tcp, SNI: ${SNI}"

PORT_CONFLICT=$(ss -tlnp 2>/dev/null | grep -E ":${LISTEN_PORT}\b" | grep -v "sing-box" || true)
if [[ -n "$PORT_CONFLICT" ]]; then
  echo "ABORT: Port ${LISTEN_PORT}/tcp is already occupied by another process:" >&2
  echo "$PORT_CONFLICT" >&2
  echo "Stop/remove that service or pass a different LISTEN_PORT." >&2
  exit 1
fi

echo "=== 2. Install base packages ==="
apt-get update -qq
PKGS=(curl jq openssl ca-certificates ufw)
if [[ "$SKIP_HARDENING" != "1" ]]; then
  PKGS+=(fail2ban unattended-upgrades)
fi
apt-get install -y -qq "${PKGS[@]}"

echo "=== 3. Kernel tuning (BBR + 16 MB buffers) & journald cap ==="
cat > /etc/sysctl.d/99-vpn-exit.conf <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 262144
net.core.wmem_default = 262144
EOF
sysctl --system >/dev/null

if [[ ! -f /etc/systemd/journald.conf.d/99-size.conf ]]; then
  mkdir -p /etc/systemd/journald.conf.d
  cat > /etc/systemd/journald.conf.d/99-size.conf <<'EOF'
[Journal]
SystemMaxUse=200M
RuntimeMaxUse=50M
EOF
  systemctl restart systemd-journald
fi

if [[ "$SKIP_HARDENING" != "1" ]]; then
  echo "=== 4. Harden SSH (key-only) & enable fail2ban ==="
  if [[ -s /root/.ssh/authorized_keys ]]; then
    # Prefix 00- ensures first-match wins ahead of cloud-init (e.g. 50-cloud-init.conf)
    rm -f /etc/ssh/sshd_config.d/99-vpn-hardening.conf
    cat > /etc/ssh/sshd_config.d/00-vpn-hardening.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
PubkeyAuthentication yes
EOF
    sshd -t
    systemctl reload ssh || systemctl reload sshd
    echo "OK: SSH key-only hardening active ($(wc -l < /root/.ssh/authorized_keys) keys)"
  else
    echo "WARN: /root/.ssh/authorized_keys is empty; skipping SSH password lockdown to avoid lockout"
  fi
  systemctl enable --now fail2ban >/dev/null 2>&1 || true
else
  echo "=== 4. Skipping SSH/fail2ban hardening (SKIP_HARDENING=1) ==="
fi

echo "=== 5. Install sing-box ${SINGBOX_VER} (linux-${ARCH}) ==="
if ! command -v sing-box >/dev/null 2>&1 || ! sing-box version 2>/dev/null | grep -q "${SINGBOX_VER}"; then
  TMPD=$(mktemp -d)
  trap 'rm -rf "${TMPD:-}"' EXIT
  curl --proto '=https' --tlsv1.2 -fsSL "https://github.com/SagerNet/sing-box/releases/download/v${SINGBOX_VER}/sing-box-${SINGBOX_VER}-linux-${ARCH}.tar.gz" -o "${TMPD}/sb.tar.gz"
  if [[ -n "${SINGBOX_SHA256:-}" ]]; then
    echo "${SINGBOX_SHA256}  ${TMPD}/sb.tar.gz" | sha256sum -c -
  fi
  tar -xzf "${TMPD}/sb.tar.gz" -C "${TMPD}"
  install -m 0755 "${TMPD}/sing-box-${SINGBOX_VER}-linux-${ARCH}/sing-box" /usr/local/bin/sing-box
  rm -rf "${TMPD}"
  trap - EXIT
fi
/usr/local/bin/sing-box version | head -n 1

echo "=== 6. Configure UFW (non-destructive) ==="
UFW_ACTIVE=0
if ufw status 2>/dev/null | grep -q "^Status: active"; then
  UFW_ACTIVE=1
fi
if [[ "$SKIP_HARDENING" == "1" && "$UFW_ACTIVE" == "0" ]]; then
  echo "INFO: UFW is inactive and SKIP_HARDENING=1 — leaving firewall untouched to protect existing services."
else
  ufw allow 22/tcp comment 'SSH' >/dev/null 2>&1 || true
  if [[ -n "$LOCK_TO_ENTRY_IP" ]]; then
    # Remove broad allow on LISTEN_PORT if present, restrict strictly to Entry VPS
    ufw delete allow "${LISTEN_PORT}/tcp" >/dev/null 2>&1 || true
    ufw allow from "${LOCK_TO_ENTRY_IP}" to any port "${LISTEN_PORT}" proto tcp comment 'sing-box REALITY (Entry only)' >/dev/null
    echo "OK: UFW restricts ${LISTEN_PORT}/tcp to Entry IP ${LOCK_TO_ENTRY_IP}"
  else
    ufw allow "${LISTEN_PORT}/tcp" comment 'sing-box REALITY' >/dev/null
    echo "OK: UFW allows ${LISTEN_PORT}/tcp"
  fi
  if [[ "$UFW_ACTIVE" == "0" ]]; then
    ufw default deny incoming >/dev/null
    ufw default allow outgoing >/dev/null
    ufw --force enable >/dev/null
  fi
fi

echo "=== 7. Generate /etc/sing-box/config.json (VLESS + REALITY) ==="
mkdir -p /etc/sing-box
chmod 700 /etc/sing-box

PUBLIC_IP=$(curl -4 -fsS --max-time 5 https://api.ipify.org 2>/dev/null \
  || curl -4 -fsS --max-time 5 https://ifconfig.co 2>/dev/null \
  || ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' \
  || true)

python3 - "$SNI" "$LISTEN_PORT" "$PUBLIC_IP" "$FORCE_ROTATE" <<'PY'
import json, os, subprocess, sys

sni = sys.argv[1]
listen_port = int(sys.argv[2])
public_ip = sys.argv[3].strip()
force_rotate = sys.argv[4] == "1"

cfg_path = "/etc/sing-box/config.json"
info_path = "/etc/sing-box/exit-client-info.json"

existing_uuid = ""
existing_priv = ""
existing_pub = ""
existing_sid = ""

if not force_rotate and os.path.isfile(cfg_path) and os.path.isfile(info_path):
    try:
        old_cfg = json.load(open(cfg_path))
        old_info = json.load(open(info_path))
        inb = old_cfg["inbounds"][0]
        if inb.get("type") == "vless" and inb.get("tls", {}).get("reality", {}).get("enabled"):
            existing_uuid = inb["users"][0]["uuid"]
            existing_priv = inb["tls"]["reality"]["private_key"]
            existing_sid = inb["tls"]["reality"]["short_id"][0]
            existing_pub = old_info.get("reality_public_key", "")
    except Exception:
        existing_uuid = existing_priv = existing_pub = existing_sid = ""

if existing_uuid and existing_priv and existing_pub and existing_sid:
    uid, priv_key, pub_key, short_id = existing_uuid, existing_priv, existing_pub, existing_sid
    print("Reusing existing REALITY credentials (pass FORCE_ROTATE=1 to rotate)")
else:
    uid = subprocess.check_output(["/usr/local/bin/sing-box", "generate", "uuid"], text=True).strip()
    kp = subprocess.check_output(["/usr/local/bin/sing-box", "generate", "reality-keypair"], text=True)
    priv_key = pub_key = ""
    for line in kp.splitlines():
        if line.startswith("PrivateKey:"):
            priv_key = line.split(":", 1)[1].strip()
        elif line.startswith("PublicKey:"):
            pub_key = line.split(":", 1)[1].strip()
    short_id = subprocess.check_output(["openssl", "rand", "-hex", "8"], text=True).strip()
    if not (uid and priv_key and pub_key and short_id):
        raise RuntimeError("Failed to generate REALITY credentials")
    print("Generated fresh REALITY keypair, UUID, and short_id")

cfg = {
    "log": {"level": "warn", "timestamp": True},
    "dns": {
        "servers": [{"tag": "dns-local", "type": "local"}],
        "final": "dns-local",
        "strategy": "ipv4_only",
    },
    "inbounds": [
        {
            "type": "vless",
            "tag": "in-vless-reality",
            "listen": "::",
            "listen_port": listen_port,
            "users": [
                {
                    "name": "entry",
                    "uuid": uid,
                    "flow": "xtls-rprx-vision",
                }
            ],
            "tls": {
                "enabled": True,
                "server_name": sni,
                "reality": {
                    "enabled": True,
                    "handshake": {
                        "server": sni,
                        "server_port": 443,
                    },
                    "private_key": priv_key,
                    "short_id": [short_id],
                },
            },
        }
    ],
    "outbounds": [
        {"type": "direct", "tag": "direct"}
    ],
    "route": {
        "rules": [
            {"action": "resolve"},
            {"ip_is_private": True, "action": "reject"},
        ],
        "final": "direct",
        "default_domain_resolver": "dns-local",
    },
}

tmp_cfg = cfg_path + ".new"
fd = os.open(tmp_cfg, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as out:
    json.dump(cfg, out, indent=2)
    out.write("\n")

subprocess.run(["/usr/local/bin/sing-box", "check", "-c", tmp_cfg], check=True)
if os.path.isfile(cfg_path):
    os.replace(cfg_path, cfg_path + ".bak")
os.replace(tmp_cfg, cfg_path)

info = {
    "type": "vless_reality",
    "server": public_ip,
    "server_port": listen_port,
    "uuid": uid,
    "sni": sni,
    "fingerprint": "chrome",
    "reality_public_key": pub_key,
    "reality_short_id": short_id,
}
fd2 = os.open(info_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd2, "w") as out:
    json.dump(info, out, indent=2)
    out.write("\n")
PY

echo "OK: /etc/sing-box/config.json validated"

echo "=== 8. Configure and start sing-box systemd service ==="
cat > /etc/systemd/system/sing-box.service <<'EOF'
[Unit]
Description=sing-box VPN Exit Service (VLESS REALITY)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/sing-box run -c /etc/sing-box/config.json
Restart=on-failure
RestartSec=3s
LimitNOFILE=65536
NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=strict
ReadOnlyPaths=/etc/sing-box
CapabilityBoundingSet=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable sing-box.service >/dev/null
systemctl restart sing-box.service
sleep 1

if ! systemctl is-active --quiet sing-box.service; then
  echo "ERROR: sing-box failed to start:" >&2
  journalctl -u sing-box.service -n 25 --no-pager >&2 || true
  if [[ -f /etc/sing-box/config.json.bak ]]; then
    cp /etc/sing-box/config.json.bak /etc/sing-box/config.json
    systemctl restart sing-box.service || true
  fi
  exit 1
fi

systemctl is-active sing-box.service
ss -tlnp | grep -E ":${LISTEN_PORT}\b" || true
echo "Public client params saved to /etc/sing-box/exit-client-info.json (chmod 600, no private key)"
echo "=== EXIT REALITY SETUP COMPLETE ==="
