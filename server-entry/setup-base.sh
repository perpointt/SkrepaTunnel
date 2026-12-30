#!/usr/bin/env bash
set -euo pipefail

# Base hardening, decoy website, and Let's Encrypt certificate issuance for Entry VPS (Ubuntu 24.04/26.04).
# Usage:
#   DOMAIN_DIRECT=app.example.uk DOMAIN_CDN=edge.example.uk bash setup-base.sh
# or:
#   bash setup-base.sh app.example.uk edge.example.uk

DOMAIN_DIRECT="${1:-${DOMAIN_DIRECT:-}}"
DOMAIN_CDN="${2:-${DOMAIN_CDN:-}}"

if [[ -z "$DOMAIN_DIRECT" || -z "$DOMAIN_CDN" ]]; then
  echo "Usage: DOMAIN_DIRECT=app.example.uk DOMAIN_CDN=edge.example.uk $0" >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

echo "=== 1. Safety check: verify SSH authorized_keys ==="
if [[ ! -s /root/.ssh/authorized_keys ]]; then
  echo "ABORT: /root/.ssh/authorized_keys is empty! Add your SSH key first." >&2
  exit 1
fi
echo "OK: authorized_keys present ($(wc -l < /root/.ssh/authorized_keys) keys)"

echo "=== 2. Install packages ==="
apt-get update -qq
apt-get install -y -qq curl jq ufw fail2ban nginx libnginx-mod-stream certbot nftables ca-certificates unattended-upgrades

echo "=== 3. Kernel tuning (BBR + 16 MB UDP buffers) & journald size cap ==="
cat > /etc/sysctl.d/99-vpn-cascade.conf <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 262144
net.core.wmem_default = 262144
EOF
sysctl --system >/dev/null

mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/99-size.conf <<'EOF'
[Journal]
SystemMaxUse=200M
RuntimeMaxUse=50M
EOF
systemctl restart systemd-journald

echo "=== 4. Harden SSH (key-only) & enable fail2ban ==="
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

systemctl enable --now fail2ban

echo "=== 5. Configure UFW firewall ==="
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment 'SSH'
ufw allow 80/tcp comment 'HTTP ACME'
ufw allow 443/tcp comment 'HTTPS SNI router'
ufw allow 443/udp comment 'Hysteria2 primary'
ufw allow 10445/udp comment 'Hysteria2 redirected internal target'
ufw allow 20000:40000/udp comment 'Hysteria2 port hopping'
ufw --force enable
ufw status numbered

echo "=== 6. Create realistic decoy website ==="
mkdir -p /var/www/decoy/.well-known/acme-challenge
cat > /var/www/decoy/index.html <<EOF
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Field Telemetry Notes</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; max-width: 720px; margin: 4rem auto; padding: 0 1.25rem; line-height: 1.65; color: #1f2937; background: #fafafa; }
    h1 { font-size: 1.9rem; margin-bottom: 0.25rem; }
    .meta { color: #6b7280; font-size: 0.9rem; margin-bottom: 2rem; }
    article { background: #fff; border: 1px solid #e5e7eb; border-radius: 10px; padding: 1.5rem; margin-bottom: 1.25rem; }
    h2 { font-size: 1.2rem; margin-top: 0; }
    footer { color: #9ca3af; font-size: 0.85rem; margin-top: 2.5rem; }
  </style>
</head>
<body>
  <h1>Field Telemetry Notes</h1>
  <div class="meta">Personal engineering notes on environmental sensors and edge logging.</div>
  <article>
    <h2>Sensor Calibration Log</h2>
    <p>Updated baseline pressure transducer readings for Station 04 after seasonal normalization. Drift remained within +/- 1.2 mm across 72 hours.</p>
  </article>
  <article>
    <h2>Low-Power Gateway Maintenance</h2>
    <p>Switched solar charge controller to MPPT profile for overcast weeks. Average packet delivery ratio improved to 98.4%.</p>
  </article>
  <footer>&copy; 2026 ${DOMAIN_DIRECT}</footer>
</body>
</html>
EOF

echo "=== 7. Temporary Nginx HTTP config for Let's Encrypt HTTP-01 ==="
rm -f /etc/nginx/sites-enabled/default
cat > /etc/nginx/sites-available/decoy-http.conf <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name ${DOMAIN_DIRECT} ${DOMAIN_CDN} _;
    root /var/www/decoy;
    index index.html;

    location ^~ /.well-known/acme-challenge/ {
        allow all;
        default_type "text/plain";
        try_files \$uri =404;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
ln -sf /etc/nginx/sites-available/decoy-http.conf /etc/nginx/sites-enabled/decoy-http.conf
nginx -t
systemctl enable --now nginx
systemctl reload nginx

echo "=== 8. Issue Let's Encrypt certificates ==="
certbot certonly --webroot -w /var/www/decoy \
  -d "${DOMAIN_DIRECT}" \
  --non-interactive --agree-tos --register-unsafely-without-email --keep-until-expiring

if certbot certonly --webroot -w /var/www/decoy \
  -d "${DOMAIN_CDN}" \
  --non-interactive --agree-tos --register-unsafely-without-email --keep-until-expiring; then
  echo "OK: Both certificates issued!"
else
  echo "WARN: CDN cert failed HTTP-01 (temporarily set Cloudflare SSL/TLS to Flexible or turn off Always Use HTTPS during issuance, then switch back to Full Strict)."
fi

ls -la /etc/letsencrypt/live/
echo "=== BASE SETUP COMPLETE ==="
