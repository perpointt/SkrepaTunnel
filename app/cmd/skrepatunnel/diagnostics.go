package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"time"
)

type syncBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

// CheckExitIP determines the visible external IP and metadata using ipify + ip-api.
func CheckExitIP() (*IpCheckResult, error) {
	client := &http.Client{Timeout: 8 * time.Second}

	resp, err := client.Get("https://api.ipify.org")
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	ipBytes, err := io.ReadAll(io.LimitReader(resp.Body, 128))
	if err != nil {
		return nil, err
	}
	ip := strings.TrimSpace(string(ipBytes))
	parsedIP, parseErr := netip.ParseAddr(ip)
	if resp.StatusCode != http.StatusOK || parseErr != nil {
		return nil, fmt.Errorf("не удалось определить внешний IP")
	}
	ip = parsedIP.Unmap().String()

	res := &IpCheckResult{
		IP:        ip,
		Country:   "—",
		ISP:       "—",
		CheckedAt: time.Now(),
	}

	gotMeta := false
	metaResp, err := client.Get("http://ip-api.com/json/" + ip + "?fields=status,country,city,isp,org,as,proxy,hosting")
	if err == nil {
		defer metaResp.Body.Close()
		var obj struct {
			Status  string `json:"status"`
			Country string `json:"country"`
			City    string `json:"city"`
			ISP     string `json:"isp"`
			Org     string `json:"org"`
			AS      string `json:"as"`
			Proxy   bool   `json:"proxy"`
			Hosting bool   `json:"hosting"`
		}
		if json.NewDecoder(metaResp.Body).Decode(&obj) == nil && obj.Status == "success" {
			gotMeta = true
			if obj.Country != "" {
				res.Country = obj.Country
			}
			res.City = obj.City
			if obj.ISP != "" {
				res.ISP = obj.ISP
			} else if obj.Org != "" {
				res.ISP = obj.Org
			}
			res.ASN = obj.AS
			res.IsProxy = obj.Proxy
			res.IsHosting = obj.Hosting
		}
	}
	if !gotMeta {
		if fbResp, err2 := client.Get("https://ipinfo.io/" + ip + "/json"); err2 == nil {
			defer fbResp.Body.Close()
			var fb struct {
				Country string `json:"country"`
				City    string `json:"city"`
				Org     string `json:"org"`
			}
			if json.NewDecoder(fbResp.Body).Decode(&fb) == nil {
				if fb.Country != "" {
					res.Country = fb.Country
				}
				res.City = fb.City
				if fb.Org != "" {
					res.ISP = fb.Org
					res.ASN = fb.Org
				}
			}
		}
	}

	return res, nil
}

// RunTransportTests boots a temporary non-TUN sing-box instance with SOCKS5 listeners
// (127.0.0.1:10891..10896) and tests up to 6 enabled server profiles.
func RunTransportTests(paths AppPaths, pf ProfilesFile) string {
	var out strings.Builder

	if _, err := os.Stat(paths.Singbox); err != nil {
		return fmt.Sprintf("ERROR: sing-box не найден по пути %s", paths.Singbox)
	}

	if _, err := BuildTestConfigOnly(paths, paths.Singbox); err != nil {
		return fmt.Sprintf("ERROR: ошибка сборки тестового конфига: %v", err)
	}

	enabled := make([]ServerProfile, 0)
	for _, p := range pf.Profiles {
		if p.Enabled {
			enabled = append(enabled, p)
			if len(enabled) == 6 {
				break
			}
		}
	}
	if len(enabled) == 0 {
		return "Нет включённых серверов для проверки."
	}

	cmd := exec.Command(paths.Singbox, "run", "-c", paths.TestCfgPath())
	hideCmdWindow(cmd)
	var stderrBuf syncBuffer
	cmd.Stderr = &stderrBuf
	if err := cmd.Start(); err != nil {
		return fmt.Sprintf("ERROR: не удалось запустить sing-box для теста: %v", err)
	}
	defer func() {
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
			_, _ = cmd.Process.Wait()
		}
	}()

	// Wait briefly for SOCKS ports to open
	ready := false
	for i := 0; i < 25; i++ {
		conn, err := net.DialTimeout("tcp", "127.0.0.1:10891", 200*time.Millisecond)
		if err == nil {
			_ = conn.Close()
			ready = true
			break
		}
		time.Sleep(200 * time.Millisecond)
	}
	if !ready {
		return fmt.Sprintf("ERROR: тестовый sing-box не запустился:\n%s", stderrBuf.String())
	}

	out.WriteString("=== Проверка включённых серверов ===\n\n")

	for idx, p := range enabled {
		port := 10891 + idx
		proxyAddr := fmt.Sprintf("127.0.0.1:%d", port)
		out.WriteString(fmt.Sprintf("[%d/%d] %s (%s)\n", idx+1, len(enabled), p.Name, p.Protocol))

		httpClient := newSocks5HTTPClient(proxyAddr, 12*time.Second)

		// 1. Check external IP + latency
		start := time.Now()
		resp, err := httpClient.Get("https://api.ipify.org")
		latency := time.Since(start).Round(time.Millisecond)
		if err != nil {
			out.WriteString(fmt.Sprintf("  ✗ Ошибка подключения: %v\n\n", err))
			continue
		}
		ipBody, _ := io.ReadAll(io.LimitReader(resp.Body, 128))
		resp.Body.Close()
		ip := strings.TrimSpace(string(ipBody))
		if resp.StatusCode != http.StatusOK || ip == "" {
			out.WriteString(fmt.Sprintf("  ✗ Неверный ответ (HTTP %d)\n\n", resp.StatusCode))
			continue
		}
		out.WriteString(fmt.Sprintf("  ✓ Внешний IP: %s (отклик: %s)\n", ip, latency))

		// 2. Check HTTPS site reachability
		t2 := time.Now()
		r2, err2 := httpClient.Get("https://www.gstatic.com/generate_204")
		lat2 := time.Since(t2).Round(time.Millisecond)
		if err2 == nil {
			r2.Body.Close()
			out.WriteString(fmt.Sprintf("  ✓ Доступ к Google/204: HTTP %d (%s)\n\n", r2.StatusCode, lat2))
		} else {
			out.WriteString(fmt.Sprintf("  ! Google/204 недоступен: %v\n\n", err2))
		}
	}

	out.WriteString("=== Проверка завершена ===\n")
	return out.String()
}

// Minimal pure-Go SOCKS5 dialer (RFC 1928, no auth, domain-name connect) to avoid extra deps.
func newSocks5HTTPClient(proxyAddr string, timeout time.Duration) *http.Client {
	tr := &http.Transport{
		DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
			return dialSocks5(ctx, proxyAddr, addr)
		},
		DisableKeepAlives: true,
	}
	return &http.Client{
		Transport: tr,
		Timeout:   timeout,
	}
}

func dialSocks5(ctx context.Context, proxyAddr, targetAddr string) (net.Conn, error) {
	host, portStr, err := net.SplitHostPort(targetAddr)
	if err != nil {
		return nil, err
	}
	port, err := strconv.Atoi(portStr)
	if err != nil || port < 1 || port > 65535 {
		return nil, fmt.Errorf("invalid port %q", portStr)
	}

	d := net.Dialer{Timeout: 8 * time.Second}
	conn, err := d.DialContext(ctx, "tcp", proxyAddr)
	if err != nil {
		return nil, err
	}
	if deadline, ok := ctx.Deadline(); ok {
		_ = conn.SetDeadline(deadline)
	}

	// Greeting: VER=5, NMETHODS=1, METHOD=0 (no auth)
	if _, err := conn.Write([]byte{0x05, 0x01, 0x00}); err != nil {
		conn.Close()
		return nil, err
	}
	var greetResp [2]byte
	if _, err := io.ReadFull(conn, greetResp[:]); err != nil {
		conn.Close()
		return nil, err
	}
	if greetResp[0] != 0x05 || greetResp[1] != 0x00 {
		conn.Close()
		return nil, fmt.Errorf("socks5 auth rejected")
	}

	// Request: VER=5, CMD=1 (CONNECT), RSV=0, ATYP=3 (DOMAINNAME)
	if len(host) > 255 {
		conn.Close()
		return nil, fmt.Errorf("hostname too long")
	}
	req := make([]byte, 0, 7+len(host))
	req = append(req, 0x05, 0x01, 0x00, 0x03, byte(len(host)))
	req = append(req, host...)
	var pbuf [2]byte
	binary.BigEndian.PutUint16(pbuf[:], uint16(port))
	req = append(req, pbuf[:]...)

	if _, err := conn.Write(req); err != nil {
		conn.Close()
		return nil, err
	}

	var hdr [4]byte
	if _, err := io.ReadFull(conn, hdr[:]); err != nil {
		conn.Close()
		return nil, err
	}
	if hdr[0] != 0x05 || hdr[1] != 0x00 {
		conn.Close()
		return nil, fmt.Errorf("socks5 connect failed (code %d)", hdr[1])
	}

	// Drain BND.ADDR + BND.PORT
	var drainLen int
	switch hdr[3] {
	case 0x01:
		drainLen = 4 + 2
	case 0x04:
		drainLen = 16 + 2
	case 0x03:
		var l [1]byte
		if _, err := io.ReadFull(conn, l[:]); err != nil {
			conn.Close()
			return nil, err
		}
		drainLen = int(l[0]) + 2
	default:
		conn.Close()
		return nil, fmt.Errorf("socks5 unknown atyp %d", hdr[3])
	}
	drain := make([]byte, drainLen)
	if _, err := io.ReadFull(conn, drain); err != nil {
		conn.Close()
		return nil, err
	}
	_ = conn.SetDeadline(time.Time{})
	return conn, nil
}
