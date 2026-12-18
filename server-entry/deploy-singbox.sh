#!/usr/bin/env bash
set -euo pipefail

# Deploys sing-box 1.14.x (Hysteria 2 + AnyTLS + VLESS/HTTPUpgrade), Nginx SNI router,
# and persistent nftables UDP port-hopping on Entry VPS.
#
# Prerequisites on server before running:
#   /root/.exit-proxy.cred    (format: host:port:username:password, chmod 600)
#   /root/.server-secrets.json (keys: anytls_password, hy2_password, hy2_obfs, vless_uuid, cdn_path)
#
# Usage:
#   DOMAIN_DIRECT=app.example.uk DOMAIN_CDN=edge.example.uk bash deploy-singbox.sh
# or:
#   bash deploy-singbox.sh app.example.uk edge.example.uk

SINGBOX_VER="${SINGBOX_VER:-1.14.4}"
DOMAIN_DIRECT="${1:-${DOMAIN_DIRECT:-}}"
DOMAIN_CDN="${2:-${DOMAIN_CDN:-}}"

if [[ -z "$DOMAIN_DIRECT" || -z "$DOMAIN_CDN" ]]; then
  echo "Usage: DOMAIN_DIRECT=app.example.uk DOMAIN_CDN=edge.example.uk $0" >&2
  exit 1
fi

EXT_IF=$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}' || true)
EXT_IF="${EXT_IF:-eth0}"
echo "Detected default network interface: ${EXT_IF}"

echo "=== 1. Install sing-box ${SINGBOX_VER} (linux-amd64) ==="
if ! command -v sing-box >/dev/null 2>&1 || ! sing-box version | grep -q "${SINGBOX_VER}"; then
  TMPD=$(mktemp -d)
  curl -fsSL "https://github.com/SagerNet/sing-box/releases/download/v${SINGBOX_VER}/sing-box-${SINGBOX_VER}-linux-amd64.tar.gz" -o "${TMPD}/sb.tar.gz"
  tar -xzf "${TMPD}/sb.tar.gz" -C "${TMPD}"
  install -m 0755 "${TMPD}/sing-box-${SINGBOX_VER}-linux-amd64/sing-box" /usr/local/bin/sing-box
  rm -rf "${TMPD}"
fi
sing-box version

echo "=== 2. Generate /etc/sing-box/config.json ==="
mkdir -p /etc/sing-box
chmod 700 /etc/sing-box

python3 - "$DOMAIN_DIRECT" <<'PY'
import json, os, sys

domain_direct = sys.argv[1]

with open("/root/.exit-proxy.cred") as f:
    host, port, user, pwd = f.read().strip().split(":", 3)

# IPRoyal ISP proxies expose HTTP on 12323 and SOCKS5 on 12324
socks_port = 12324 if port == "12323" else int(port)

with open("/root/.server-secrets.json") as f:
    sec = json.load(f)

cfg = {
    "log": {"level": "warn", "timestamp": True},
    "inbounds": [
        {
            "type": "anytls",
            "tag": "in-anytls",
            "listen": "127.0.0.1",
            "listen_port": 10443,
            "users": [{"name": "client", "password": sec["anytls_password"]}],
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
            "users": [{"name": "client", "password": sec["hy2_password"]}],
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
            "users": [{"name": "client", "uuid": sec["vless_uuid"]}],
            "transport": {
                "type": "httpupgrade",
                "path": sec["cdn_path"],
            },
        },
    ],
    "outbounds": [
        {
            "type": "socks",
            "tag": "exit-isp",
            "server": host,
            "server_port": socks_port,
            "version": "5",
            "username": user,
            "password": pwd,
        },
        {
            "type": "direct",
            "tag": "direct-entry",
        },
    ],
    "route": {
        "rules": [
            {"ip_is_private": True, "action": "reject"},
            # Route DNS port 53 directly from Entry VPS (3ms latency; avoids SOCKS5 port-53 rejections)
            {"port": 53, "outbound": "direct-entry"},
        ],
        "final": "exit-isp",
    },
}

fd = os.open("/etc/sing-box/config.json", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as out:
    json.dump(cfg, out, indent=2)
    out.write("\n")

with open("/tmp/.cdn_path", "w") as pf:
    pf.write(sec["cdn_path"])
PY

/usr/local/bin/sing-box check -c /etc/sing-box/config.json
echo "OK: sing-box server config validated"

CDN_PATH=$(cat /tmp/.cdn_path)
rm -f /tmp/.cdn_path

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
        default            127.0.0.1:8443;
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

# HTTPS backend for Cloudflare CDN (Full Strict + HTTPUpgrade)
server {
    listen 127.0.0.1:8443 ssl;
    http2 on;
    server_name ${DOMAIN_CDN} _;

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
systemctl enable --now sing-box.service

# Clean up temporary secret files on server
rm -f /root/.server-secrets.json /root/.exit-proxy.cred

sleep 2
systemctl is-active nginx vpn-porthop sing-box
ss -tulpn | grep -E ':(443|80|8080|8443|10443|10444|10445)\b' || true
echo "=== DEPLOY COMPLETE ==="
