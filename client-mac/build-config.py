#!/usr/bin/env python3
"""Builds sing-box 1.14 client configs from secrets/profiles.json and client-mac/vpn-rules.json."""
import ipaddress
import json
import os
import shutil
import subprocess
import sys

ROOT = os.environ.get("SKREPA_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SECRETS_DIR = os.path.join(ROOT, "secrets")
RULES_PATH = os.path.join(ROOT, "client-mac", "vpn-rules.json")
PROFILES_PATH = os.path.join(SECRETS_DIR, "profiles.json")
SECRETS_PATH = os.path.join(SECRETS_DIR, "server-secrets.json")

OUT_CLIENT = os.path.join(SECRETS_DIR, "client-config.json")
OUT_TEST = os.path.join(SECRETS_DIR, "client-socks-test.json")

METACUBEX_BASE = "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo"
REFILTER_BASE = "https://github.com/1andrevich/Re-filter-lists/releases/latest/download"

# Catalog of verified local/remote .srs rule-sets: tag -> (url, is_domain_set)
RULE_SET_CATALOG = {
    "geosite-openai": (f"{METACUBEX_BASE}/geosite/openai.srs", True),
    "geosite-anthropic": (f"{METACUBEX_BASE}/geosite/anthropic.srs", True),
    "geosite-category-ai": (f"{METACUBEX_BASE}/geosite/category-ai-!cn.srs", True),
    "geosite-google": (f"{METACUBEX_BASE}/geosite/google.srs", True),
    "geosite-youtube": (f"{METACUBEX_BASE}/geosite/youtube.srs", True),
    "geosite-github": (f"{METACUBEX_BASE}/geosite/github.srs", True),
    "geosite-telegram": (f"{METACUBEX_BASE}/geosite/telegram.srs", True),
    "geoip-telegram": (f"{METACUBEX_BASE}/geoip/telegram.srs", False),
    "geosite-instagram": (f"{METACUBEX_BASE}/geosite/instagram.srs", True),
    "geosite-facebook": (f"{METACUBEX_BASE}/geosite/facebook.srs", True),
    "geosite-twitter": (f"{METACUBEX_BASE}/geosite/twitter.srs", True),
    "geosite-discord": (f"{METACUBEX_BASE}/geosite/discord.srs", True),
    "geosite-reddit": (f"{METACUBEX_BASE}/geosite/reddit.srs", True),
    "geosite-notion": (f"{METACUBEX_BASE}/geosite/notion.srs", True),
    "geosite-figma": (f"{METACUBEX_BASE}/geosite/figma.srs", True),
    "geosite-spotify": (f"{METACUBEX_BASE}/geosite/spotify.srs", True),
    "geosite-netflix": (f"{METACUBEX_BASE}/geosite/netflix.srs", True),
    "geosite-docker": (f"{METACUBEX_BASE}/geosite/docker.srs", True),
    "geosite-jetbrains": (f"{METACUBEX_BASE}/geosite/jetbrains.srs", True),
    "refilter-domains": (f"{REFILTER_BASE}/ruleset-domain-refilter_domains.srs", True),
    "refilter-ips": (f"{REFILTER_BASE}/ruleset-ip-refilter_ipsum.srs", False),
}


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
        transport_host = p.get("transport_host") or sni
        return {
            "type": "vless",
            "tag": tag,
            "server": p["server"],
            "server_port": int(p.get("server_port") or 443),
            "uuid": p.get("uuid", ""),
            "transport": {
                "type": "httpupgrade",
                "host": transport_host,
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

    raise ValueError(f"Unsupported protocol '{proto}' in profile '{tag}'")


def build_outbounds(profiles_data: dict) -> tuple[list, list[str]]:
    enabled = [p for p in profiles_data.get("profiles", []) if p.get("enabled", True)]
    if not enabled:
        raise ValueError("No enabled server profiles found in secrets/profiles.json")

    profile_obs = [profile_to_outbound(p) for p in enabled]
    tags = [o["tag"] for o in profile_obs]

    default_tag = profiles_data.get("default_profile_id")
    if default_tag not in tags:
        default_tag = tags[0]

    selector_list = tags + ["proxy-auto", "direct"]
    outbounds = [
        {
            "type": "selector",
            "tag": "proxy-select",
            "outbounds": selector_list,
            "default": default_tag,
        },
        {
            "type": "urltest",
            "tag": "proxy-auto",
            "outbounds": tags,
            "url": "https://www.gstatic.com/generate_204",
            "interval": "2m",
            "tolerance": 120,
        },
        *profile_obs,
        {"type": "direct", "tag": "direct"},
    ]
    return outbounds, tags


def write_secret_json(path: str, data: dict) -> None:
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


def normalize_ip_or_cidr(entry: str) -> str | None:
    s = entry.strip()
    if not s:
        return None
    try:
        if "/" in s:
            net = ipaddress.ip_network(s, strict=False)
            return str(net)
        addr = ipaddress.ip_address(s)
        return f"{addr}/32" if addr.version == 4 else f"{addr}/128"
    except ValueError:
        return None


def main() -> int:
    direct_dns_ip = None
    if len(sys.argv) >= 3 and sys.argv[1] == "--direct-dns" and sys.argv[2].strip():
        direct_dns_ip = sys.argv[2].strip()

    profiles_data = json.load(open(PROFILES_PATH))
    sec = json.load(open(SECRETS_PATH))
    rules = json.load(open(RULES_PATH))

    domains = []
    suffixes = []
    cidrs = list(dict.fromkeys(c for x in rules.get("vpn_ip_cidrs", []) if (c := normalize_ip_or_cidr(x))))
    for x in rules.get("vpn_domains", []):
        if (c := normalize_ip_or_cidr(x)):
            if c not in cidrs:
                cidrs.append(c)
        elif x.strip():
            domains.append(x.strip().lower())
    for x in rules.get("vpn_domain_suffixes", []):
        if (c := normalize_ip_or_cidr(x)):
            if c not in cidrs:
                cidrs.append(c)
        elif x.strip():
            suffixes.append(x.strip().lower())

    keywords = rules.get("vpn_domain_keywords", [])
    procs = rules.get("vpn_process_names", [])
    direct_cidrs = list(dict.fromkeys(c for x in rules.get("direct_ip_cidrs", []) if (c := normalize_ip_or_cidr(x))))
    direct_suffixes = []
    for x in rules.get("direct_domain_suffixes", []):
        if (c := normalize_ip_or_cidr(x)):
            if c not in direct_cidrs:
                direct_cidrs.append(c)
        elif x.strip():
            direct_suffixes.append(x.strip().lower())
    enabled_sets = rules.get("enabled_rule_sets", [])

    rulesets_dir = os.path.join(ROOT, "client-mac", "rulesets")
    rule_sets = []
    domain_set_tags = []
    all_set_tags = []
    for tag in enabled_sets:
        if tag not in RULE_SET_CATALOG:
            print(f"WARN: unknown rule_set '{tag}', skipping", file=sys.stderr)
            continue
        _, is_domain_set = RULE_SET_CATALOG[tag]
        local_path = os.path.join(rulesets_dir, f"{tag}.srs")
        if not os.path.isfile(local_path):
            print(f"WARN: missing local ruleset {local_path}, skipping", file=sys.stderr)
            continue
        rule_sets.append(
            {
                "tag": tag,
                "type": "local",
                "format": "binary",
                "path": local_path,
            }
        )
        all_set_tags.append(tag)
        if is_domain_set:
            domain_set_tags.append(tag)

    dns_rules = []
    if direct_suffixes:
        dns_rules.append({"domain_suffix": direct_suffixes, "server": "dns-direct"})
    if domains or suffixes or keywords:
        r = {"server": "dns-vpn"}
        if domains:
            r["domain"] = domains
        if suffixes:
            r["domain_suffix"] = suffixes
        if keywords:
            r["domain_keyword"] = keywords
        dns_rules.append(r)
    if procs:
        dns_rules.append({"process_name": procs, "server": "dns-vpn"})
    if domain_set_tags:
        dns_rules.append({"rule_set": domain_set_tags, "server": "dns-vpn"})

    route_rules = [
        {"port": 53, "action": "hijack-dns"},
        {"ip_is_private": True, "outbound": "direct"},
        {"action": "sniff", "timeout": "100ms"},
    ]

    if direct_suffixes:
        route_rules.append({"domain_suffix": direct_suffixes, "outbound": "direct"})
    if direct_cidrs:
        route_rules.append({"ip_cidr": direct_cidrs, "outbound": "direct"})

    # Reject QUIC (UDP 443) only for VPN-targeted traffic so direct sites keep HTTP/3
    if domains or suffixes or keywords:
        q = {"network": "udp", "port": 443, "action": "reject"}
        if domains:
            q["domain"] = domains
        if suffixes:
            q["domain_suffix"] = suffixes
        if keywords:
            q["domain_keyword"] = keywords
        route_rules.append(q)
    if cidrs:
        route_rules.append({"network": "udp", "port": 443, "ip_cidr": cidrs, "action": "reject"})
    if procs:
        route_rules.append({"network": "udp", "port": 443, "process_name": procs, "action": "reject"})
    if all_set_tags:
        route_rules.append({"network": "udp", "port": 443, "rule_set": all_set_tags, "action": "reject"})

    if domains or suffixes or keywords:
        m = {"outbound": "proxy-select"}
        if domains:
            m["domain"] = domains
        if suffixes:
            m["domain_suffix"] = suffixes
        if keywords:
            m["domain_keyword"] = keywords
        route_rules.append(m)

    if cidrs:
        route_rules.append({"ip_cidr": cidrs, "outbound": "proxy-select"})

    if procs:
        route_rules.append({"process_name": procs, "outbound": "proxy-select"})

    if all_set_tags:
        route_rules.append({"rule_set": all_set_tags, "outbound": "proxy-select"})

    outbounds, tags = build_outbounds(profiles_data)

    clash_api = {
        "external_controller": "127.0.0.1:9090",
        "secret": sec["clash_secret"],
    }

    client_cfg = {
        "log": {"level": "warn", "timestamp": True},
        "experimental": {
            "clash_api": clash_api,
            "cache_file": {
                "enabled": True,
                "path": os.path.join(ROOT, "reports", "sing-box-cache.db"),
            },
        },
        "dns": {
            "servers": [
                (
                    {"tag": "dns-direct", "type": "udp", "server": direct_dns_ip}
                    if direct_dns_ip
                    else {"tag": "dns-direct", "type": "dhcp"}
                ),
                {"tag": "dns-vpn", "type": "udp", "server": "1.1.1.1", "detour": "proxy-select"},
            ],
            "rules": dns_rules,
            "final": "dns-direct",
            "strategy": "ipv4_only",
        },
        "inbounds": [
            {
                "type": "tun",
                "tag": "tun-in",
                "address": ["172.19.0.1/30"],
                "auto_route": True,
                "strict_route": True,
                "stack": "system",
            }
        ],
        "outbounds": outbounds,
        "route": {
            "rule_set": rule_sets,
            "rules": route_rules,
            "final": "direct",
            "auto_detect_interface": True,
            "default_domain_resolver": "dns-direct",
        },
    }

    # Build non-TUN local SOCKS test config for up to first 6 profiles (ports 10891+)
    test_inbounds = []
    test_rules = []
    for idx, t in enumerate(tags[:6]):
        in_tag = f"test-{idx}"
        test_inbounds.append(
            {"type": "socks", "tag": in_tag, "listen": "127.0.0.1", "listen_port": 10891 + idx}
        )
        test_rules.append({"inbound": [in_tag], "outbound": t})

    test_cfg = {
        "log": {"level": "warn", "timestamp": True},
        "dns": {
            "servers": [{"tag": "dns-direct", "type": "local"}],
            "final": "dns-direct",
            "strategy": "ipv4_only",
        },
        "inbounds": test_inbounds,
        "outbounds": outbounds,
        "route": {
            "rules": test_rules,
            "final": "direct",
            "default_domain_resolver": "dns-direct",
        },
    }

    write_secret_json(OUT_CLIENT, client_cfg)
    write_secret_json(OUT_TEST, test_cfg)

    singbox_bin = (
        shutil.which("sing-box")
        or ("/usr/local/libexec/skrepa-singbox" if os.access("/usr/local/libexec/skrepa-singbox", os.X_OK) else None)
        or "/opt/homebrew/bin/sing-box"
    )
    for label, path in [("client-config.json", OUT_CLIENT), ("client-socks-test.json", OUT_TEST)]:
        r = subprocess.run([singbox_bin, "check", "-c", path], capture_output=True, text=True)
        if r.returncode != 0:
            print(f"ERROR validating {label}:\n{r.stderr}", file=sys.stderr)
            return 1
        print(f"OK: {label} validated ({len(tags)} profiles, {len(rule_sets)} rule_sets)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
