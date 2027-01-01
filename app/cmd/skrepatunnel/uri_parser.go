package main

import (
	"crypto/rand"
	"encoding/binary"
	"errors"
	"fmt"
	"net/url"
	"strconv"
	"strings"
)

var (
	ErrUnsupportedScheme    = errors.New("Поддерживаются ссылки hy2://, hysteria2://, vless:// и anytls://.")
	ErrInvalidURL           = errors.New("Не удалось разобрать ссылку. Проверь, что она скопирована целиком.")
	ErrMissingHost          = errors.New("В ссылке не найден адрес сервера.")
	ErrUnsupportedVlessMode = errors.New("Поддерживаются только VLESS + REALITY и VLESS + HTTPUpgrade/WS.")

	reservedOutboundTags = map[string]bool{
		"proxy-select": true,
		"proxy-auto":   true,
		"direct":       true,
	}
)

func randomIntRange(min, max int) int {
	var b [4]byte
	_, _ = rand.Read(b[:])
	v := int(binary.BigEndian.Uint32(b[:]) & 0x7fffffff)
	return min + (v % (max - min + 1))
}

func MakeSlug(text string) string {
	return MakeUniqueSlug(text, nil)
}

func MakeUniqueSlug(text string, existing map[string]bool) string {
	var b strings.Builder
	prevDash := false
	for _, r := range strings.ToLower(text) {
		isASCIIAlphaNum := (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9')
		if isASCIIAlphaNum {
			b.WriteRune(r)
			prevDash = false
		} else if !prevDash && b.Len() > 0 {
			b.WriteByte('-')
			prevDash = true
		}
	}
	base := strings.Trim(b.String(), "-")
	if base == "" {
		base = "server"
	}
	if len(base) > 20 {
		base = strings.TrimRight(base[:20], "-")
		if base == "" {
			base = "server"
		}
	}
	for i := 0; i < 64; i++ {
		cand := fmt.Sprintf("%s-%d", base, randomIntRange(100, 999))
		if !reservedOutboundTags[cand] && !existing[cand] {
			return cand
		}
	}
	return fmt.Sprintf("%s-%s", base, RandomHex(4))
}

func EmptyProfile(protocol string) ServerProfile {
	if protocol == "" {
		protocol = "hysteria2"
	}
	p := ServerProfile{
		ID:          fmt.Sprintf("srv-%d", randomIntRange(1000, 9999)),
		Name:        "Новый сервер",
		Protocol:    protocol,
		Enabled:     true,
		ServerPort:  443,
		HopInterval: "30s",
		Path:        "/",
		Fingerprint: "chrome",
	}
	if protocol == "hysteria2" {
		p.ServerPorts = "20000:40000"
		p.UpMbps = 100
		p.DownMbps = 100
	}
	return p
}

// ParseURI imports hy2://, hysteria2://, anytls://, and vless:// links into a ServerProfile.
func ParseURI(raw string) (ServerProfile, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return ServerProfile{}, ErrInvalidURL
	}
	u, err := url.Parse(trimmed)
	if err != nil || u.Scheme == "" {
		return ServerProfile{}, ErrInvalidURL
	}
	scheme := strings.ToLower(u.Scheme)
	host := u.Hostname()
	if host == "" {
		return ServerProfile{}, ErrMissingHost
	}

	port := 443
	if portStr := u.Port(); portStr != "" {
		if n, err := strconv.Atoi(portStr); err == nil && n > 0 {
			port = n
		}
	}

	query := map[string]string{}
	for k, vals := range u.Query() {
		lk := strings.ToLower(k)
		if _, exists := query[lk]; !exists && len(vals) > 0 {
			query[lk] = vals[0]
		}
	}

	fragment := strings.TrimSpace(u.Fragment)
	if decoded, err := url.PathUnescape(fragment); err == nil {
		fragment = strings.TrimSpace(decoded)
	}
	title := host
	if fragment != "" {
		title = fragment
	}
	slug := MakeSlug(title)

	user := ""
	if u.User != nil {
		user = u.User.Username()
		if pw, hasPw := u.User.Password(); hasPw && pw != "" {
			// Some hy2 URIs use user:pass@host
			if user != "" {
				user = user + ":" + pw
			} else {
				user = pw
			}
		}
	}

	getOr := func(key, fallback string) string {
		if v := strings.TrimSpace(query[key]); v != "" {
			return v
		}
		return fallback
	}

	switch scheme {
	case "hy2", "hysteria2":
		p := EmptyProfile("hysteria2")
		p.ID = slug
		p.Name = title
		p.Server = host
		p.ServerPort = port
		p.ServerPorts = strings.ReplaceAll(query["mport"], "-", ":")
		p.SNI = getOr("sni", host)
		p.Password = user
		p.ObfsPassword = query["obfs-password"]
		if up, err := strconv.Atoi(query["upmbps"]); err == nil && up > 0 {
			p.UpMbps = up
		} else {
			p.UpMbps = 100
		}
		if down, err := strconv.Atoi(query["downmbps"]); err == nil && down > 0 {
			p.DownMbps = down
		} else {
			p.DownMbps = 100
		}
		p.Notes = "Импортировано из URI"
		return p, nil

	case "anytls":
		p := EmptyProfile("anytls")
		p.ID = slug
		p.Name = title
		p.Server = host
		p.ServerPort = port
		p.SNI = getOr("sni", host)
		p.Password = user
		p.Fingerprint = getOr("fp", "chrome")
		p.Notes = "Импортировано из URI"
		return p, nil

	case "vless":
		security := strings.ToLower(query["security"])
		netType := strings.ToLower(getOr("type", "tcp"))
		if security == "reality" {
			p := EmptyProfile("vless_reality")
			p.ID = slug
			p.Name = title
			p.Server = host
			p.ServerPort = port
			p.UUID = user
			p.SNI = getOr("sni", host)
			p.Fingerprint = getOr("fp", "chrome")
			p.RealityPublicKey = query["pbk"]
			p.RealityShortID = query["sid"]
			p.Notes = "Импортировано из VLESS REALITY URI"
			return p, nil
		}
		if netType == "httpupgrade" || netType == "ws" {
			p := EmptyProfile("vless_httpupgrade")
			p.ID = slug
			p.Name = title
			p.Server = host
			p.ServerPort = port
			p.UUID = user
			sni := query["sni"]
			hostHdr := query["host"]
			if sni == "" {
				sni = hostHdr
			}
			if sni == "" {
				sni = host
			}
			p.SNI = sni
			if hostHdr != "" {
				p.TransportHost = hostHdr
			} else {
				p.TransportHost = sni
			}
			pathVal := query["path"]
			if pathVal == "" {
				pathVal = "/"
			}
			if dec, err := url.PathUnescape(pathVal); err == nil {
				pathVal = dec
			}
			p.Path = pathVal
			p.Fingerprint = getOr("fp", "chrome")
			p.Notes = "Импортировано из VLESS HTTPUpgrade URI"
			return p, nil
		}
		return ServerProfile{}, ErrUnsupportedVlessMode

	default:
		return ServerProfile{}, ErrUnsupportedScheme
	}
}
