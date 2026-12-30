#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${1:-${SCRIPT_DIR}/rulesets}"
mkdir -p "$DEST"

METACUBEX="https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo"
REFILTER="https://github.com/1andrevich/Re-filter-lists/releases/latest/download"

download_one() {
  local tag="$1"
  local url="$2"
  local tmp="${DEST}/${tag}.srs.tmp.$$"
  if curl --proto '=https' --tlsv1.2 -fsSL --max-time 25 "$url" -o "$tmp" && [[ -s "$tmp" ]]; then
    # Verify sing-box binary rule-set magic header ("SRS") before replacing working file
    local magic
    magic=$(LC_ALL=C head -c 3 "$tmp" 2>/dev/null || true)
    if [[ "$magic" != "SRS" ]]; then
      rm -f "$tmp"
      echo "FAIL: ${tag}.srs (invalid SRS header — possible captive portal / block page)" >&2
      return 1
    fi
    mv -f "$tmp" "${DEST}/${tag}.srs"
    echo "OK: ${tag}.srs ($(wc -c < "${DEST}/${tag}.srs" | tr -d ' ') bytes)"
  else
    rm -f "$tmp"
    echo "FAIL: ${tag}.srs" >&2
    return 1
  fi
}

download_one "geosite-openai"      "${METACUBEX}/geosite/openai.srs"
download_one "geosite-anthropic"   "${METACUBEX}/geosite/anthropic.srs"
download_one "geosite-category-ai" "${METACUBEX}/geosite/category-ai-!cn.srs"
download_one "geosite-google"      "${METACUBEX}/geosite/google.srs"
download_one "geosite-youtube"     "${METACUBEX}/geosite/youtube.srs"
download_one "geosite-github"      "${METACUBEX}/geosite/github.srs"
download_one "geosite-telegram"    "${METACUBEX}/geosite/telegram.srs"
download_one "geoip-telegram"      "${METACUBEX}/geoip/telegram.srs"
download_one "geosite-instagram"   "${METACUBEX}/geosite/instagram.srs"
download_one "geosite-facebook"    "${METACUBEX}/geosite/facebook.srs"
download_one "geosite-twitter"     "${METACUBEX}/geosite/twitter.srs"
download_one "geosite-discord"     "${METACUBEX}/geosite/discord.srs"
download_one "geosite-reddit"      "${METACUBEX}/geosite/reddit.srs"
download_one "geosite-notion"      "${METACUBEX}/geosite/notion.srs"
download_one "geosite-figma"       "${METACUBEX}/geosite/figma.srs"
download_one "geosite-spotify"     "${METACUBEX}/geosite/spotify.srs"
download_one "geosite-netflix"     "${METACUBEX}/geosite/netflix.srs"
download_one "geosite-docker"      "${METACUBEX}/geosite/docker.srs"
download_one "geosite-jetbrains"   "${METACUBEX}/geosite/jetbrains.srs"
download_one "refilter-domains"    "${REFILTER}/ruleset-domain-refilter_domains.srs"
download_one "refilter-ips"        "${REFILTER}/ruleset-ip-refilter_ipsum.srs"

echo "=== All 21 local rule-sets updated ==="
