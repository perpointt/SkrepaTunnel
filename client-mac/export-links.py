#!/usr/bin/env python3
"""Exports shareable/importable URI links (hy2://, anytls://, vless://) from secrets/profiles.json
into secrets/import-links.txt (chmod 600, gitignored). Never prints secrets to stdout."""
import json
import os
from urllib.parse import quote, urlencode

ROOT = os.environ.get("SKREPA_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROFILES_PATH = os.path.join(ROOT, "secrets", "profiles.json")
OUT_PATH = os.path.join(ROOT, "secrets", "import-links.txt")


def profile_to_uri(p: dict) -> str:
    proto = p.get("protocol", "")
    name = p.get("name") or p.get("id") or "server"
    frag = quote(name, safe="")
    server = p.get("server", "")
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
        path = p.get("path") or "/"
        params = [
            ("encryption", "none"),
            ("security", "tls"),
            ("type", "httpupgrade"),
            ("sni", sni),
            ("host", sni),
            ("path", path),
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


def main() -> int:
    data = json.load(open(PROFILES_PATH))
    lines = [
        "# Ссылки для импорта серверов в SkrepaTunnel (и мобильные клиенты: Happ / Streisand / Shadowrocket / v2rayN)",
        "# Файл лежит в secrets/ (chmod 600, исключён из git) — никому не передавай эти ссылки!",
        "",
    ]
    count = 0
    for idx, p in enumerate(data.get("profiles", []), start=1):
        uri = profile_to_uri(p)
        lines.append(f"# {idx}. {p.get('name', p.get('id'))} [{p.get('protocol')}]")
        lines.append(uri)
        lines.append("")
        count += 1

    fd = os.open(OUT_PATH, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write("\n".join(lines))

    print(f"OK: Exported {count} server links to {OUT_PATH} (chmod 600)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
