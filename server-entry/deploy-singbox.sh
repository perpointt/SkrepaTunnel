#!/usr/bin/env bash
set -euo pipefail

# Deploys sing-box 1.14.x (multi-tenant Hysteria 2 + AnyTLS + VLESS/HTTPUpgrade), Nginx SNI router,
# and persistent nftables UDP port-hopping on Entry VPS.
#
# Prerequisites on server before running:
#   /root/.server-secrets.json  (shared keys: hy2_obfs, cdn_path + per-tenant `users` map)
#   /root/.tenants.json         (multi-tenant exit inventory; falls back to legacy /root/.exit-proxy.cred)
#
# Usage:
#   Full deploy:
#     DOMAIN_DIRECT=app.example.uk DOMAIN_CDN=edge.example.uk bash deploy-singbox.sh
#     bash deploy-singbox.sh app.example.uk edge.example.uk
#   Fast atomic sing-box config sync only (keeps Nginx/nftables/certs untouched):
#     bash deploy-singbox.sh --singbox-only app.example.uk edge.example.uk

SINGBOX_VER="${SINGBOX_VER:-1.14.4}"
SINGBOX_ONLY=0

POSITIONAL=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --singbox-only) SINGBOX_ONLY=1; shift ;;
    *) POSITIONAL+=("$1"); shift ;;
  esac
done
set -- "${POSITIONAL[@]+"${POSITIONAL[@]}"}"

DOMAIN_DIRECT="${1:-${DOMAIN_DIRECT:-}}"
DOMAIN_CDN="${2:-${DOMAIN_CDN:-}}"

if [[ -z "$DOMAIN_DIRECT" || -z "$DOMAIN_CDN" ]]; then
  echo "Usage: DOMAIN_DIRECT=app.example.uk DOMAIN_CDN=edge.example.uk $0 [--singbox-only]" >&2
  exit 1
fi

cleanup_temp_secrets() {
  rm -f /root/.server-secrets.json /root/.tenants.json /root/.exit-proxy.cred /tmp/.cdn_path
}
trap cleanup_temp_secrets EXIT

echo "=== 1. Ensure sing-box ${SINGBOX_VER} (linux-amd64) ==="
if ! command -v sing-box >/dev/null 2>&1 || ! sing-box version 2>/dev/null | grep -q "${SINGBOX_VER}"; then
  ARCH_RAW=$(uname -m)
  case "$ARCH_RAW" in
    x86_64) ARCH="amd64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *) echo "ERROR: Unsupported arch ${ARCH_RAW}" >&2; exit 1 ;;
  esac
  TMPD=$(mktemp -d)
  curl --proto '=https' --tlsv1.2 -fsSL "https://github.com/SagerNet/sing-box/releases/download/v${SINGBOX_VER}/sing-box-${SINGBOX_VER}-linux-${ARCH}.tar.gz" -o "${TMPD}/sb.tar.gz"
  if [[ -n "${SINGBOX_SHA256:-}" ]]; then
    echo "${SINGBOX_SHA256}  ${TMPD}/sb.tar.gz" | sha256sum -c -
  fi
  tar -xzf "${TMPD}/sb.tar.gz" -C "${TMPD}"
  install -m 0755 "${TMPD}/sing-box-${SINGBOX_VER}-linux-${ARCH}/sing-box" /usr/local/bin/sing-box
  rm -rf "${TMPD}"
fi
/usr/local/bin/sing-box version | head -n 1

echo "=== 2. Generate and validate /etc/sing-box/config.json (atomic) ==="
mkdir -p /etc/sing-box
chmod 700 /etc/sing-box

python3 - "$DOMAIN_DIRECT" <<'PY'
import json, os, sys

domain_direct = sys.argv[1]

with open("/root/.server-secrets.json") as f:
    sec = json.load(f)

if os.path.isfile("/root/.tenants.json"):
    tenants_raw = json.load(open("/root/.tenants.json")).get("tenants", [])
elif os.path.isfile("/root/.exit-proxy.cred"):
    host, port, user, pwd = open("/root/.exit-proxy.cred").read().strip().split(":", 3)
    socks_port = 12324 if port == "12323" else int(port)
    tenants_raw = [
        {
            "id": "owner",
            "name": "EU Static ISP",
            "enabled": True,
            "exit": {
                "type": "socks",
                "server": host,
                "server_port": socks_port,
                "version": "5",
                "username": user,
                "password": pwd,
            },
        }
    ]
else:
    raise SystemExit("ERROR: Neither /root/.tenants.json nor /root/.exit-proxy.cred found")

enabled_tenants = [t for t in tenants_raw if t.get("enabled", True)]
if not enabled_tenants:
    raise SystemExit("ERROR: No enabled tenants in /root/.tenants.json")

users_map = sec.get("users") if isinstance(sec.get("users"), dict) else {}


def get_tenant_creds(tid: str) -> dict:
    if tid in users_map:
        return users_map[tid]
    # Backward compatibility for single-tenant server-secrets.json
    if tid in ("owner", "client", "mac") and sec.get("hy2_password"):
        return {
            "hy2_password": sec["hy2_password"],
            "anytls_password": sec["anytls_password"],
            "vless_uuid": sec["vless_uuid"],
        }
    raise SystemExit(f"ERROR: Missing credentials in server-secrets.json -> users.{tid}")


def exit_to_outbound(tid: str, ex: dict) -> dict:
    tag = f"exit-{tid}"
    etype = ex.get("type", "")

    if etype == "socks":
        port = int(ex.get("server_port") or 12324)
        if port == 12323:
            port = 12324
        ob = {
            "type": "socks",
            "tag": tag,
            "server": ex["server"],
            "server_port": port,
            "version": str(ex.get("version") or "5"),
        }
        if ex.get("username"):
            ob["username"] = ex["username"]
        if ex.get("password"):
            ob["password"] = ex["password"]
        return ob

    if etype == "vless_reality":
        return {
            "type": "vless",
            "tag": tag,
            "server": ex["server"],
            "server_port": int(ex.get("server_port") or 443),
            "uuid": ex["uuid"],
            "flow": "xtls-rprx-vision",
            "tls": {
                "enabled": True,
                "server_name": ex.get("sni") or "www.microsoft.com",
                "utls": {
                    "enabled": True,
                    "fingerprint": ex.get("fingerprint") or "chrome",
                },
                "reality": {
                    "enabled": True,
                    "public_key": ex["reality_public_key"],
                    "short_id": ex["reality_short_id"],
                },
            },
        }

    if etype == "direct":
        return {"type": "direct", "tag": tag}

    raise SystemExit(f"ERROR: Unsupported exit type '{etype}' for tenant '{tid}'")


anytls_users = []
hy2_users = []
vless_users = []
outbounds = []
route_rules = [
    # Resolve domain destinations before checking ip_is_private to block DNS-rebinding / SSRF
    {"action": "resolve"},
    {"ip_is_private": True, "action": "reject"},
    # Route DNS port 53 directly from Entry VPS (3ms latency; avoids SOCKS5 port-53 rejections)
    {"port": 53, "outbound": "direct-entry"},
]

for t in enabled_tenants:
    tid = t["id"]
    creds = get_tenant_creds(tid)
    anytls_users.append({"name": tid, "password": creds["anytls_password"]})
    hy2_users.append({"name": tid, "password": creds["hy2_password"]})
    vless_users.append({"name": tid, "uuid": creds["vless_uuid"]})
    outbounds.append(exit_to_outbound(tid, t["exit"]))
    route_rules.append({"auth_user": [tid], "outbound": f"exit-{tid}"})

# Strict isolation: any inbound traffic without a matching auth_user is rejected
route_rules.append(
    {"inbound": ["in-anytls", "in-hy2", "in-vless-cdn"], "action": "reject"}
)

outbounds.append({"type": "direct", "tag": "direct-entry"})

cfg = {
    "log": {"level": "warn", "timestamp": True},
    "dns": {
        "servers": [{"tag": "dns-local", "type": "local"}],
        "final": "dns-local",
        "strategy": "ipv4_only",
    },
    "inbounds": [
        {
            "type": "anytls",
            "tag": "in-anytls",
            "listen": "127.0.0.1",
            "listen_port": 10443,
            "users": anytls_users,
            "padding_scheme": [
                "stop=8",
                "0=30-30",
                "1=100-400",
                "2=400-500,c,500-1000,c,500-1000,c,500-1000,c,500-1000",
                "3=9-9,500-1000",
                "4=500-1000",
                "5=500-1000",
                "6=500-1000",
                "7=500-1000",
            ],
            "tls": {
                "enabled": True,
                "server_name": domain_direct,
                "certificate_path": f"/etc/letsencrypt/live/{domain_direct}/fullchain.pem",
                "key_path": f"/etc/letsencrypt/live/{domain_direct}/privkey.pem",
            },
        },
        {
            "type": "hysteria2",
            "tag": "in-hy2",
            "listen": "::",
            "listen_port": 10445,
            "up_mbps": 100,
            "down_mbps": 100,
            "users": hy2_users,
            "obfs": {"type": "salamander", "password": sec["hy2_obfs"]},
            "masquerade": "http://127.0.0.1:8080",
            "tls": {
                "enabled": True,
                "server_name": domain_direct,
                "certificate_path": f"/etc/letsencrypt/live/{domain_direct}/fullchain.pem",
                "key_path": f"/etc/letsencrypt/live/{domain_direct}/privkey.pem",
            },
        },
        {
            "type": "vless",
            "tag": "in-vless-cdn",
            "listen": "127.0.0.1",
            "listen_port": 10444,
            "users": vless_users,
            "transport": {
                "type": "httpupgrade",
                "path": sec["cdn_path"],
            },
        },
    ],
    "outbounds": outbounds,
    "route": {
        "rules": route_rules,
        "final": "direct-entry",
        "default_domain_resolver": "dns-local",
    },
}

fd = os.open("/etc/sing-box/config.json.new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as out:
    json.dump(cfg, out, indent=2)
    out.write("\n")

fd_cdn = os.open("/tmp/.cdn_path", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd_cdn, "w") as pf:
    pf.write(sec["cdn_path"])

print(f"Generated sing-box config for {len(enabled_tenants)} tenant(s): {[t['id'] for t in enabled_tenants]}")
PY

/usr/local/bin/sing-box check -c /etc/sing-box/config.json.new
echo "OK: sing-box server config validated"

if [[ -f /etc/sing-box/config.json ]]; then
  cp -a /etc/sing-box/config.json /etc/sing-box/config.json.bak
fi
mv /etc/sing-box/config.json.new /etc/sing-box/config.json
chmod 600 /etc/sing-box/config.json

# Read CDN_PATH into memory BEFORE wiping temporary secret files
CDN_PATH=$(cat /tmp/.cdn_path)

# Remove temporary secret files BEFORE restarting sing-box (in case SSH session rides over the VPN tunnel)
cleanup_temp_secrets

if [[ "$SINGBOX_ONLY" == "1" ]]; then
  echo "=== 3. Restarting sing-box (--singbox-only mode) ==="
  systemctl restart sing-box.service
  sleep 1
  if ! systemctl is-active --quiet sing-box.service; then
    echo "ERROR: sing-box failed to start! Rolling back to previous config..." >&2
    journalctl -u sing-box.service -n 25 --no-pager >&2 || true
    if [[ -f /etc/sing-box/config.json.bak ]]; then
      cp -a /etc/sing-box/config.json.bak /etc/sing-box/config.json
      systemctl restart sing-box.service || true
    fi
    exit 1
  fi
  systemctl is-active nginx vpn-porthop sing-box
  echo "=== SING-BOX SYNC COMPLETE ==="
  exit 0
fi

EXT_IF=$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}' || true)
EXT_IF="${EXT_IF:-eth0}"
echo "Detected default network interface: ${EXT_IF}"

echo "=== 3. Configure Nginx SNI router (:443) + decoy (:8080) + Cloudflare CDN HTTPS (:8443) ==="
cat > /etc/nginx/nginx.conf <<EOF
user www-data;
worker_processes auto;
pid /run/nginx.pid;
error_log /var/log/nginx/error.log warn;
include /etc/nginx/modules-enabled/*.conf;

events {
    worker_connections 2048;
}

stream {
    map \$ssl_preread_server_name \$sni_backend {
        ${DOMAIN_DIRECT}   127.0.0.1:10443;
        ${DOMAIN_CDN}      127.0.0.1:8443;
        default            127.0.0.1:8444;
    }

    server {
        listen 443 reuseport;
        listen [::]:443 reuseport;
        ssl_preread on;
        proxy_pass \$sni_backend;
        proxy_connect_timeout 5s;
        proxy_timeout 10m;
    }
}

http {
    sendfile on;
    tcp_nopush on;
    keepalive_timeout 65;
    server_tokens off;
    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    access_log off;

    include /etc/nginx/sites-enabled/*;
}
EOF

rm -f /etc/nginx/sites-enabled/decoy-http.conf
cat > /etc/nginx/sites-available/vpn-entry.conf <<EOF
# Port 80: Let's Encrypt HTTP-01 + redirect to HTTPS
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name ${DOMAIN_DIRECT} ${DOMAIN_CDN} _;

    location ^~ /.well-known/acme-challenge/ {
        root /var/www/decoy;
        allow all;
        default_type "text/plain";
        try_files \$uri =404;
    }

    location / {
        return 301 https://\$host\$request_uri;
    }
}

# Local decoy site for Hysteria2 masquerade
server {
    listen 127.0.0.1:8080;
    server_name _;
    root /var/www/decoy;
    index index.html;

    location / {
        try_files \$uri \$uri/ =404;
    }
}

# Reject unknown SNI / direct IP TLS probes without leaking DOMAIN_CDN certificate
server {
    listen 127.0.0.1:8444 ssl default_server;
    ssl_reject_handshake on;
}

# HTTPS backend for Cloudflare CDN (Full Strict + HTTPUpgrade)
server {
    listen 127.0.0.1:8443 ssl;
    http2 on;
    server_name ${DOMAIN_CDN};

    ssl_certificate /etc/letsencrypt/live/${DOMAIN_CDN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${DOMAIN_CDN}/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;

    root /var/www/decoy;
    index index.html;

    location = ${CDN_PATH} {
        if (\$http_upgrade !~* "^websocket\$") {
            return 404;
        }
        proxy_pass http://127.0.0.1:10444;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 300s;
        proxy_send_timeout 300s;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
ln -sf /etc/nginx/sites-available/vpn-entry.conf /etc/nginx/sites-enabled/vpn-entry.conf
nginx -t
systemctl restart nginx

echo "=== 4. Configure persistent nftables UDP port-hopping (443 & 20000-40000 -> 10445) ==="
cat > /etc/nftables-hy2.nft <<EOF
table inet hy2_porthop
delete table inet hy2_porthop
table inet hy2_porthop {
    chain prerouting {
        type nat hook prerouting priority dstnat; policy accept;
        iifname "${EXT_IF}" udp dport { 443, 20000-40000 } redirect to :10445
    }
}
EOF

# Allow redirected destination port in UFW (PREROUTING runs before INPUT)
ufw allow 10445/udp comment 'Hysteria2 internal target' >/dev/null

nft add table inet hy2_porthop 2>/dev/null || true
nft -f /etc/nftables-hy2.nft

cat > /etc/systemd/system/vpn-porthop.service <<'EOF'
[Unit]
Description=Hysteria2 UDP Port Hopping nftables rules
After=network-online.target ufw.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'nft add table inet hy2_porthop 2>/dev/null || true; nft -f /etc/nftables-hy2.nft'
ExecStop=/usr/sbin/nft delete table inet hy2_porthop

[Install]
WantedBy=multi-user.target
EOF

echo "=== 5. Configure sing-box systemd service & certbot deploy hook ==="
cat > /etc/systemd/system/sing-box.service <<'EOF'
[Unit]
Description=sing-box VPN Entry Service
After=network-online.target nginx.service vpn-porthop.service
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
ReadOnlyPaths=/etc/sing-box /etc/letsencrypt
CapabilityBoundingSet=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF

mkdir -p /etc/letsencrypt/renewal-hooks/deploy
cat > /etc/letsencrypt/renewal-hooks/deploy/reload-vpn.sh <<'EOF'
#!/usr/bin/env bash
systemctl reload nginx
systemctl restart sing-box
EOF
chmod +x /etc/letsencrypt/renewal-hooks/deploy/reload-vpn.sh

systemctl daemon-reload
systemctl enable --now vpn-porthop.service
systemctl enable sing-box.service
systemctl restart sing-box.service

sleep 2
systemctl is-active nginx vpn-porthop sing-box
ss -tulpn | grep -E ':(443|80|8080|8443|10443|10444|10445)\b' || true
echo "=== DEPLOY COMPLETE ==="
