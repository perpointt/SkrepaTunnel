#!/usr/bin/env python3
"""Multi-tenant inventory, secret management, link export, and non-TUN test config generator.

Manages:
  - secrets/tenants.json         (declarative list of tenants -> exit outbounds)
  - secrets/server-secrets.json  (shared Entry VPS params + per-tenant credentials under `users`)
  - secrets/clients/<id>-links.txt (per-tenant import links for SkrepaTunnel / mobile apps)
  - secrets/tenants-test.json    (non-TUN local SOCKS5 test config for all tenants)

Never prints passwords, UUIDs, or private keys to stdout or stderr.
"""
import argparse
import json
import os
import re
import secrets as pysecrets
import subprocess
import sys
import uuid as pyuuid
from urllib.parse import quote, urlencode

ROOT = os.environ.get("SKREPA_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SECRETS_DIR = os.path.join(ROOT, "secrets")
CLIENTS_DIR = os.path.join(SECRETS_DIR, "clients")
TENANTS_PATH = os.path.join(SECRETS_DIR, "tenants.json")
SECRETS_PATH = os.path.join(SECRETS_DIR, "server-secrets.json")
PROFILES_PATH = os.path.join(SECRETS_DIR, "profiles.json")
LEGACY_EXIT_PATH = os.path.join(SECRETS_DIR, "exit-proxy.txt")
INFRA_PATH = os.path.join(SECRETS_DIR, "infra.env")
TEST_CFG_PATH = os.path.join(SECRETS_DIR, "tenants-test.json")
TEST_MAP_PATH = os.path.join(SECRETS_DIR, "tenants-test-map.json")


def write_secret_json(path: str, data: dict) -> None:
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


def write_secret_text(path: str, text: str) -> None:
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)


def load_infra_env() -> dict:
    env = {}
    if not os.path.isfile(INFRA_PATH):
        return env
    with open(INFRA_PATH) as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            env[k.strip()] = v.strip().strip('"').strip("'")
    return env


def load_secrets() -> dict:
    if not os.path.isfile(SECRETS_PATH):
        raise SystemExit(f"ERROR: {SECRETS_PATH} not found. Initialize Entry VPS secrets first.")
    return json.load(open(SECRETS_PATH))


def ensure_user_creds(sec: dict, tenant_id: str) -> bool:
    """Ensures sec['users'][tenant_id] exists. Returns True if modified."""
    changed = False
    if "users" not in sec or not isinstance(sec["users"], dict):
        sec["users"] = {}
        changed = True
    if tenant_id not in sec["users"]:
        if tenant_id == "owner" and sec.get("hy2_password") and sec.get("anytls_password") and sec.get("vless_uuid"):
            sec["users"][tenant_id] = {
                "hy2_password": sec["hy2_password"],
                "anytls_password": sec["anytls_password"],
                "vless_uuid": sec["vless_uuid"],
            }
        else:
            sec["users"][tenant_id] = {
                "hy2_password": pysecrets.token_hex(16),
                "anytls_password": pysecrets.token_hex(16),
                "vless_uuid": str(pyuuid.uuid4()),
            }
        changed = True
    else:
        u = sec["users"][tenant_id]
        if not u.get("hy2_password"):
            u["hy2_password"] = pysecrets.token_hex(16)
            changed = True
        if not u.get("anytls_password"):
            u["anytls_password"] = pysecrets.token_hex(16)
            changed = True
        if not u.get("vless_uuid"):
            u["vless_uuid"] = str(pyuuid.uuid4())
            changed = True
    return changed


def parse_socks_cred_file(path: str) -> dict:
    raw = open(path).read().strip()
    parts = raw.split(":", 3)
    if len(parts) != 4:
        raise ValueError(f"Expected host:port:username:password in {path}")
    host, port_str, user, pwd = parts
    port = 12324 if port_str == "12323" else int(port_str)
    return {
        "type": "socks",
        "server": host,
        "server_port": port,
        "version": "5",
        "username": user,
        "password": pwd,
    }


def cmd_migrate(_args) -> int:
    os.makedirs(SECRETS_DIR, mode=0o700, exist_ok=True)
    sec = load_secrets()
    sec_changed = False

    if not os.path.isfile(TENANTS_PATH):
        tenants = []
        if os.path.isfile(LEGACY_EXIT_PATH):
            exit_cfg = parse_socks_cred_file(LEGACY_EXIT_PATH)
            tenants.append(
                {
                    "id": "owner",
                    "name": "EU Static ISP",
                    "enabled": True,
                    "direct_link": False,
                    "exit": exit_cfg,
                }
            )
            sec_changed = ensure_user_creds(sec, "owner") or sec_changed
            write_secret_json(TENANTS_PATH, {"tenants": tenants})
            print("OK: Migrated legacy exit-proxy.txt -> secrets/tenants.json (tenant 'owner')")
        else:
            write_secret_json(TENANTS_PATH, {"tenants": []})
            print("OK: Created empty secrets/tenants.json")
    else:
        data = json.load(open(TENANTS_PATH))
        for t in data.get("tenants", []):
            sec_changed = ensure_user_creds(sec, t["id"]) or sec_changed

    if sec_changed:
        write_secret_json(SECRETS_PATH, sec)
        print("OK: Updated secrets/server-secrets.json with per-tenant `users` map (existing owner creds preserved)")
    return 0


def validate_tenant_id(tid: str) -> None:
    if not re.match(r"^[a-z0-9][a-z0-9_-]{0,31}$", tid):
        raise SystemExit(f"ERROR: invalid tenant id '{tid}' (allowed: a-z, 0-9, _, -)")


def upsert_tenant(tid: str, name: str, exit_cfg: dict, direct_link: bool, enabled: bool = True) -> None:
    validate_tenant_id(tid)
    cmd_migrate(None)

    data = json.load(open(TENANTS_PATH))
    tenants = data.get("tenants", [])
    entry = {
        "id": tid,
        "name": name,
        "enabled": enabled,
        "direct_link": direct_link,
        "exit": exit_cfg,
    }

    updated = False
    for i, t in enumerate(tenants):
        if t.get("id") == tid:
            tenants[i] = entry
            updated = True
            break
    if not updated:
        tenants.append(entry)

    data["tenants"] = tenants
    write_secret_json(TENANTS_PATH, data)

    sec = load_secrets()
    if ensure_user_creds(sec, tid):
        write_secret_json(SECRETS_PATH, sec)
        print(f"OK: Generated Entry VPS credentials for tenant '{tid}'")

    action = "Updated" if updated else "Added"
    print(f"OK: {action} tenant '{tid}' ({name}) -> {exit_cfg['type']} {exit_cfg.get('server')}:{exit_cfg.get('server_port')}")


def cmd_upsert_exit(args) -> int:
    exit_cfg = json.load(open(args.exit_json))
    if not exit_cfg.get("server") and args.fallback_server:
        exit_cfg["server"] = args.fallback_server
    if not exit_cfg.get("server"):
        raise SystemExit("ERROR: Exit server IP/host is empty in exit JSON")
    direct_link = (not args.no_direct_link) and (exit_cfg.get("type") == "vless_reality")
    upsert_tenant(args.id, args.name or args.id, exit_cfg, direct_link=direct_link)
    return 0


def cmd_upsert_socks(args) -> int:
    exit_cfg = parse_socks_cred_file(args.cred_file)
    upsert_tenant(args.id, args.name or args.id, exit_cfg, direct_link=False)
    return 0


def cmd_set_enabled(args) -> int:
    tid = args.id or args.pos_id
    state = args.state or args.pos_state
    if not tid or state not in ("on", "off"):
        raise SystemExit("Usage: manage-tenants.py set-enabled <tenant_id> {on|off} (or --id <id> --state {on|off})")
    data = json.load(open(TENANTS_PATH))
    found = False
    for t in data.get("tenants", []):
        if t.get("id") == tid:
            t["enabled"] = state == "on"
            found = True
            break
    if not found:
        raise SystemExit(f"ERROR: tenant '{tid}' not found in {TENANTS_PATH}")
    write_secret_json(TENANTS_PATH, data)
    print(f"OK: tenant '{tid}' enabled={state == 'on'}")
    return 0


def cmd_list(_args) -> int:
    if not os.path.isfile(TENANTS_PATH):
        print("No secrets/tenants.json found. Run 'manage-tenants.py migrate' first.")
        return 0
    data = json.load(open(TENANTS_PATH))
    print(f"{'ID':<16} {'ENABLED':<8} {'EXIT TYPE':<15} {'EXIT TARGET':<26} {'DIRECT':<7} NAME")
    print("-" * 92)
    for t in data.get("tenants", []):
        ex = t.get("exit", {})
        target = f"{ex.get('server', '-')}:{ex.get('server_port', '-')}" if ex.get("type") != "direct" else "entry-direct"
        print(
            f"{t.get('id', ''):<16} {str(t.get('enabled', True)):<8} {ex.get('type', ''):<15} "
            f"{target:<26} {str(t.get('direct_link', False)):<7} {t.get('name', '')}"
        )
    return 0


def make_tenant_profiles(t: dict, sec: dict, infra: dict) -> list[dict]:
    tid = t["id"]
    name = t.get("name") or tid
    ex = t.get("exit", {})
    u = sec["users"][tid]

    entry_host = infra.get("ENTRY_HOST", "")
    domain_direct = infra.get("DOMAIN_DIRECT", "")
    domain_cdn = infra.get("DOMAIN_CDN", "")
    hy2_obfs = sec.get("hy2_obfs", "")
    cdn_path = sec.get("cdn_path", "/")

    profiles = [
        {
            "id": f"{tid}-hy2",
            "name": f"LT → {name} (Hysteria 2)",
            "protocol": "hysteria2",
            "enabled": True,
            "server": entry_host,
            "server_port": 443,
            "server_ports": "20000:40000",
            "hop_interval": "30s",
            "sni": domain_direct,
            "password": u["hy2_password"],
            "obfs_password": hy2_obfs,
            "uuid": "",
            "path": "",
            "up_mbps": 100,
            "down_mbps": 100,
            "fingerprint": "chrome",
            "reality_public_key": "",
            "reality_short_id": "",
            "notes": "Основной скоростной UDP-канал через Entry VPS (Литва)",
        },
        {
            "id": f"{tid}-anytls",
            "name": f"LT → {name} (AnyTLS TCP)",
            "protocol": "anytls",
            "enabled": True,
            "server": entry_host,
            "server_port": 443,
            "server_ports": "",
            "hop_interval": "",
            "sni": domain_direct,
            "password": u["anytls_password"],
            "obfs_password": "",
            "uuid": "",
            "path": "",
            "up_mbps": 0,
            "down_mbps": 0,
            "fingerprint": "chrome",
            "reality_public_key": "",
            "reality_short_id": "",
            "notes": "Запасной TCP 443 канал через Entry VPS (Литва)",
        },
        {
            "id": f"{tid}-cdn",
            "name": f"LT → {name} (Cloudflare CDN)",
            "protocol": "vless_httpupgrade",
            "enabled": True,
            "server": domain_cdn,
            "server_port": 443,
            "server_ports": "",
            "hop_interval": "",
            "sni": domain_cdn,
            "password": "",
            "obfs_password": "",
            "uuid": u["vless_uuid"],
            "path": cdn_path,
            "up_mbps": 0,
            "down_mbps": 0,
            "fingerprint": "chrome",
            "reality_public_key": "",
            "reality_short_id": "",
            "notes": "Аварийный канал через Cloudflare CDN → Entry VPS (Литва)",
        },
    ]

    if t.get("direct_link") and ex.get("type") == "vless_reality":
        profiles.append(
            {
                "id": f"{tid}-direct",
                "name": f"Direct → {name} (VLESS REALITY)",
                "protocol": "vless_reality",
                "enabled": True,
                "server": ex["server"],
                "server_port": int(ex.get("server_port") or 443),
                "server_ports": "",
                "hop_interval": "",
                "sni": ex.get("sni") or "www.microsoft.com",
                "password": "",
                "obfs_password": "",
                "uuid": ex["uuid"],
                "path": "",
                "up_mbps": 0,
                "down_mbps": 0,
                "fingerprint": ex.get("fingerprint") or "chrome",
                "reality_public_key": ex["reality_public_key"],
                "reality_short_id": ex["reality_short_id"],
                "notes": "Запасной прямой канал на Exit VPS (в обход Литвы)",
            }
        )

    return profiles


def profile_to_uri(p: dict) -> str:
    proto = p["protocol"]
    name = p.get("name") or p["id"]
    frag = quote(name, safe="")
    server = p["server"]
    port = int(p.get("server_port") or 443)
    sni = p.get("sni") or server
    fp = p.get("fingerprint") or "chrome"

    if proto == "hysteria2":
        pwd = quote(p.get("password", ""), safe="")
        params = [("sni", sni)]
        ports = (p.get("server_ports") or "").strip()
        if ports:
            params.append(("mport", ports.replace(":", "-")))
        obfs = (p.get("obfs_password") or "").strip()
        if obfs:
            params.append(("obfs", "salamander"))
            params.append(("obfs-password", obfs))
        if int(p.get("up_mbps") or 0) > 0:
            params.append(("upmbps", str(int(p["up_mbps"]))))
        if int(p.get("down_mbps") or 0) > 0:
            params.append(("downmbps", str(int(p["down_mbps"]))))
        return f"hy2://{pwd}@{server}:{port}/?{urlencode(params)}#{frag}"

    if proto == "anytls":
        pwd = quote(p.get("password", ""), safe="")
        params = [("sni", sni), ("fp", fp)]
        return f"anytls://{pwd}@{server}:{port}/?{urlencode(params)}#{frag}"

    if proto == "vless_httpupgrade":
        uid = quote(p.get("uuid", ""), safe="")
        params = [
            ("encryption", "none"),
            ("security", "tls"),
            ("type", "httpupgrade"),
            ("sni", sni),
            ("host", sni),
            ("path", p.get("path") or "/"),
            ("fp", fp),
            ("alpn", "http/1.1"),
        ]
        return f"vless://{uid}@{server}:{port}?{urlencode(params)}#{frag}"

    if proto == "vless_reality":
        uid = quote(p.get("uuid", ""), safe="")
        params = [
            ("encryption", "none"),
            ("flow", "xtls-rprx-vision"),
            ("security", "reality"),
            ("type", "tcp"),
            ("sni", sni),
            ("fp", fp),
            ("pbk", p.get("reality_public_key", "")),
            ("sid", p.get("reality_short_id", "")),
        ]
        return f"vless://{uid}@{server}:{port}?{urlencode(params)}#{frag}"

    raise ValueError(f"Unsupported protocol: {proto}")


def profile_to_outbound(p: dict) -> dict:
    tag = p["id"]
    proto = p["protocol"]
    fp = p.get("fingerprint") or "chrome"
    sni = p.get("sni") or p["server"]

    if proto == "hysteria2":
        ob = {
            "type": "hysteria2",
            "tag": tag,
            "server": p["server"],
            "password": p.get("password", ""),
            "tls": {"enabled": True, "server_name": sni},
        }
        ports = (p.get("server_ports") or "").strip()
        if ports:
            ob["server_ports"] = [ports]
            ob["hop_interval"] = (p.get("hop_interval") or "30s").strip()
        else:
            ob["server_port"] = int(p.get("server_port") or 443)
        if int(p.get("up_mbps") or 0) > 0:
            ob["up_mbps"] = int(p["up_mbps"])
        if int(p.get("down_mbps") or 0) > 0:
            ob["down_mbps"] = int(p["down_mbps"])
        obfs = (p.get("obfs_password") or "").strip()
        if obfs:
            ob["obfs"] = {"type": "salamander", "password": obfs}
        return ob

    if proto == "anytls":
        return {
            "type": "anytls",
            "tag": tag,
            "server": p["server"],
            "server_port": int(p.get("server_port") or 443),
            "password": p.get("password", ""),
            "idle_session_check_interval": "30s",
            "idle_session_timeout": "30s",
            "min_idle_session": 3,
            "tls": {
                "enabled": True,
                "server_name": sni,
                "utls": {"enabled": True, "fingerprint": fp},
            },
        }

    if proto == "vless_httpupgrade":
        return {
            "type": "vless",
            "tag": tag,
            "server": p["server"],
            "server_port": int(p.get("server_port") or 443),
            "uuid": p.get("uuid", ""),
            "transport": {
                "type": "httpupgrade",
                "host": sni,
                "path": p.get("path") or "/",
            },
            "tls": {
                "enabled": True,
                "server_name": sni,
                "alpn": ["http/1.1"],
                "utls": {"enabled": True, "fingerprint": fp},
            },
        }

    if proto == "vless_reality":
        return {
            "type": "vless",
            "tag": tag,
            "server": p["server"],
            "server_port": int(p.get("server_port") or 443),
            "uuid": p.get("uuid", ""),
            "flow": "xtls-rprx-vision",
            "tls": {
                "enabled": True,
                "server_name": sni,
                "utls": {"enabled": True, "fingerprint": fp},
                "reality": {
                    "enabled": True,
                    "public_key": p.get("reality_public_key", ""),
                    "short_id": p.get("reality_short_id", ""),
                },
            },
        }

    raise ValueError(f"Unsupported protocol: {proto}")


def cmd_export_all(_args) -> int:
    cmd_migrate(None)
    infra = load_infra_env()
    for req in ("ENTRY_HOST", "DOMAIN_DIRECT", "DOMAIN_CDN"):
        if not infra.get(req):
            raise SystemExit(f"ERROR: {req} missing in {INFRA_PATH}")

    sec = load_secrets()
    data = json.load(open(TENANTS_PATH))
    os.makedirs(CLIENTS_DIR, mode=0o700, exist_ok=True)

    test_inbounds = []
    test_outbounds = []
    test_rules = []
    test_map = []
    next_port = 10911

    exported = 0
    for t in data.get("tenants", []):
        if not t.get("enabled", True):
            continue
        tid = t["id"]
        name = t.get("name") or tid
        profiles = make_tenant_profiles(t, sec, infra)

        lines = [
            f"# SkrepaTunnel — ссылки для подключения: {name} (tenant: {tid})",
            "# Импортируй в SkrepaTunnel.app («Серверы» → «Импорт по ссылке») или в Happ / Streisand / Shadowrocket / v2rayN.",
            "# Персональный файл (chmod 600, в .gitignore) — передавай только владельцу этого профиля!",
            "",
        ]
        for idx, p in enumerate(profiles, start=1):
            lines.append(f"# {idx}. {p['name']} [{p['protocol']}]")
            lines.append(profile_to_uri(p))
            lines.append("")

            in_tag = f"in-{p['id']}"
            test_inbounds.append(
                {
                    "type": "socks",
                    "tag": in_tag,
                    "listen": "127.0.0.1",
                    "listen_port": next_port,
                }
            )
            test_outbounds.append(profile_to_outbound(p))
            test_rules.append({"inbound": [in_tag], "outbound": p["id"]})
            test_map.append(
                {
                    "tenant_id": tid,
                    "profile_id": p["id"],
                    "name": p["name"],
                    "protocol": p["protocol"],
                    "port": next_port,
                    "expected_server": t.get("exit", {}).get("server", ""),
                }
            )
            next_port += 1

        out_file = os.path.join(CLIENTS_DIR, f"{tid}-links.txt")
        write_secret_text(out_file, "\n".join(lines))
        exported += 1
        print(f"OK: Exported {len(profiles)} links -> secrets/clients/{tid}-links.txt (chmod 600)")

    test_outbounds.append({"type": "direct", "tag": "direct"})
    test_cfg = {
        "log": {"level": "warn", "timestamp": True},
        "dns": {
            "servers": [{"tag": "dns-direct", "type": "local"}],
            "final": "dns-direct",
            "strategy": "ipv4_only",
        },
        "inbounds": test_inbounds,
        "outbounds": test_outbounds,
        "route": {
            "rules": test_rules,
            "final": "direct",
            "default_domain_resolver": "dns-direct",
        },
    }
    write_secret_json(TEST_CFG_PATH, test_cfg)
    write_secret_json(TEST_MAP_PATH, {"entries": test_map})

    # Validate generated test config with local sing-box if available
    for sb in ("/usr/local/libexec/skrepa-singbox", "/opt/homebrew/bin/sing-box"):
        if os.path.isfile(sb) and os.access(sb, os.X_OK):
            r = subprocess.run([sb, "check", "-c", TEST_CFG_PATH], capture_output=True, text=True)
            if r.returncode != 0:
                print(f"ERROR validating tenants-test.json:\n{r.stderr}", file=sys.stderr)
                return 1
            print(f"OK: secrets/tenants-test.json validated ({len(test_map)} endpoints across {exported} tenants)")
            break

    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Manage multi-tenant Exit VPS/proxy configs.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("migrate", help="Migrate legacy exit-proxy.txt + server-secrets.json to multi-tenant format")
    sub.add_parser("list", help="List configured tenants without secrets")
    sub.add_parser("export-all", help="Export per-tenant link files and non-TUN test config")

    p_exit = sub.add_parser("upsert-exit", help="Add or update a tenant from an exit JSON file")
    p_exit.add_argument("--id", required=True)
    p_exit.add_argument("--name", default="")
    p_exit.add_argument("--exit-json", required=True)
    p_exit.add_argument("--fallback-server", default="")
    p_exit.add_argument("--no-direct-link", action="store_true")

    p_socks = sub.add_parser("upsert-socks", help="Add or update a SOCKS5 ISP proxy tenant from host:port:user:pass file")
    p_socks.add_argument("--id", required=True)
    p_socks.add_argument("--name", default="")
    p_socks.add_argument("--cred-file", required=True)

    p_en = sub.add_parser("set-enabled", help="Enable or disable a tenant")
    p_en.add_argument("pos_id", nargs="?", default="")
    p_en.add_argument("pos_state", nargs="?", choices=["on", "off"], default=None)
    p_en.add_argument("--id", default="")
    p_en.add_argument("--state", choices=["on", "off"], default=None)

    args = parser.parse_args()
    handlers = {
        "migrate": cmd_migrate,
        "list": cmd_list,
        "export-all": cmd_export_all,
        "upsert-exit": cmd_upsert_exit,
        "upsert-socks": cmd_upsert_socks,
        "set-enabled": cmd_set_enabled,
    }
    return handlers[args.cmd](args)


if __name__ == "__main__":
    raise SystemExit(main())
