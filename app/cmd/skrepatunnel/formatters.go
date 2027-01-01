package main

import (
	"fmt"
	"net/netip"
	"strconv"
	"strings"
)

// NormalizeDomain cleans a URL, user@host, host:port, leading dots, or www. prefix.
func NormalizeDomain(input string) string {
	s := strings.ToLower(strings.TrimSpace(input))
	if idx := strings.Index(s, "://"); idx != -1 {
		s = s[idx+3:]
	}
	if idx := strings.LastIndex(s, "@"); idx != -1 {
		s = s[idx+1:]
	}
	if idx := strings.Index(s, "/"); idx != -1 {
		s = s[:idx]
	}
	if idx := strings.Index(s, ":"); idx != -1 {
		s = s[:idx]
	}
	s = strings.TrimLeft(s, ".")
	s = strings.TrimPrefix(s, "www.")
	return s
}

// NormalizeIPOrCIDR parses IPv4/IPv6 addresses or CIDRs (also accepting ip:port, [ipv6]:port,
// http://ip:port/path, user@ip) and returns a canonical CIDR string (e.g. "38.7.145.241/32").
func NormalizeIPOrCIDR(input string) (string, bool) {
	s := strings.TrimSpace(input)
	if s == "" {
		return "", false
	}
	if idx := strings.Index(s, "://"); idx != -1 {
		s = s[idx+3:]
	}
	if idx := strings.LastIndex(s, "@"); idx != -1 {
		s = s[idx+1:]
	}

	// Explicit CIDR suffix first (e.g. 38.7.145.0/24 or 2001:db8::/32)
	if slashIdx := strings.Index(s, "/"); slashIdx != -1 {
		hostPart := s[:slashIdx]
		rest := s[slashIdx+1:]
		if prefixLen, err := strconv.Atoi(rest); err == nil {
			unbracketed := strings.Trim(hostPart, "[]")
			if addr, err := netip.ParseAddr(unbracketed); err == nil {
				addr = addr.Unmap()
				maxBits := 32
				if addr.Is6() {
					maxBits = 128
				}
				if prefixLen >= 0 && prefixLen <= maxBits {
					return fmt.Sprintf("%s/%d", addr.String(), prefixLen), true
				}
			}
		}
		// Otherwise it might be a URL path like http://38.7.145.241:8080/login
		s = hostPart
	}

	// Bracketed IPv6 with optional :port
	if strings.HasPrefix(s, "[") {
		if closeIdx := strings.Index(s, "]"); closeIdx != -1 {
			inside := s[1:closeIdx]
			if addr, err := netip.ParseAddr(inside); err == nil && addr.Is6() {
				return fmt.Sprintf("%s/128", addr.String()), true
			}
		}
		return "", false
	}

	// Plain IPv4 or IPv6
	if addr, err := netip.ParseAddr(s); err == nil {
		addr = addr.Unmap()
		if addr.Is4() {
			return fmt.Sprintf("%s/32", addr.String()), true
		}
		return fmt.Sprintf("%s/128", addr.String()), true
	}

	// IPv4:port
	if colon := strings.LastIndex(s, ":"); colon != -1 && strings.Index(s, ":") == colon {
		hostPart := s[:colon]
		portPart := s[colon+1:]
		if _, err := strconv.Atoi(portPart); err == nil {
			if addr, err := netip.ParseAddr(hostPart); err == nil && addr.Is4() {
				return fmt.Sprintf("%s/32", addr.String()), true
			}
		}
	}

	return "", false
}

var twoLevelCCTLD = map[string]bool{
	"co.uk":  true,
	"org.uk": true,
	"com.au": true,
	"com.br": true,
	"co.jp":  true,
	"com.tr": true,
	"com.ua": true,
}

// SuggestedRootDomain extracts the registrable root domain (e.g. api.sub.example.com -> example.com).
func SuggestedRootDomain(host string) string {
	if cidr, ok := NormalizeIPOrCIDR(host); ok {
		return cidr
	}
	clean := NormalizeDomain(host)
	parts := strings.Split(clean, ".")
	if len(parts) <= 2 {
		return clean
	}
	lastTwo := strings.Join(parts[len(parts)-2:], ".")
	if twoLevelCCTLD[lastTwo] && len(parts) >= 3 {
		return strings.Join(parts[len(parts)-3:], ".")
	}
	return lastTwo
}

func appendUnique(list []string, item string) []string {
	for _, x := range list {
		if x == item {
			return list
		}
	}
	return append(list, item)
}

func containsString(list []string, target string) bool {
	for _, x := range list {
		if x == target {
			return true
		}
	}
	return false
}

func removeString(list []string, target string) []string {
	out := make([]string, 0, len(list))
	for _, x := range list {
		if x != target {
			out = append(out, x)
		}
	}
	return out
}
