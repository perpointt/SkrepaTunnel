package main

import "strings"

const ksLANRemoteIPs = "10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,224.0.0.0/4,255.255.255.255,fe80::/10,fc00::/7,ff00::/8"

type ksFirewallRule struct {
	Name string
	Args []string
}

func (r ksFirewallRule) netshAddArgs() []string {
	args := make([]string, 0, len(r.Args)+9)
	args = append(args,
		"advfirewall", "firewall", "add", "rule",
		"name="+r.Name,
		"dir=out",
		"action=allow",
	)
	args = append(args, r.Args...)
	args = append(args, "profile=any", "enable=yes")
	return args
}

// buildKillSwitchRules returns the Windows Firewall allow-list rules for Kill Switch.
// Note: 255.255.255.255 is specified without /32 and IPv6 loopback (::1) is omitted
// because netsh advfirewall / WFP rejects them in remoteip (Windows allows loopback internally).
func buildKillSwitchRules(absSingbox string) []ksFirewallRule {
	return []ksFirewallRule{
		{Name: "SkrepaTunnel-KS-SingBox", Args: []string{"program=" + absSingbox}},
		{Name: "SkrepaTunnel-KS-TUN", Args: []string{"localip=172.19.0.1/30"}},
		{Name: "SkrepaTunnel-KS-DHCP", Args: []string{"protocol=UDP", "localport=68", "remoteport=67"}},
		{Name: "SkrepaTunnel-KS-LAN-TCP", Args: []string{"protocol=TCP", "remoteip=" + ksLANRemoteIPs, "remoteport=1-52,54-65535"}},
		{Name: "SkrepaTunnel-KS-LAN-UDP", Args: []string{"protocol=UDP", "remoteip=" + ksLANRemoteIPs, "remoteport=1-52,54-65535"}},
		{Name: "SkrepaTunnel-KS-LAN-ICMPv4", Args: []string{"protocol=icmpv4", "remoteip=10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"}},
		{Name: "SkrepaTunnel-KS-LAN-ICMPv6", Args: []string{"protocol=icmpv6", "remoteip=fe80::/10,fc00::/7,ff00::/8"}},
		{Name: "SkrepaTunnel-KS-Loopback", Args: []string{"remoteip=127.0.0.0/8"}},
	}
}

func killSwitchRuleNames() []string {
	rules := buildKillSwitchRules("")
	names := make([]string, len(rules))
	for i, r := range rules {
		names[i] = r.Name
	}
	return names
}

// firstErrorLine returns the first non-empty trimmed line of command output,
// falling back to err.Error() so verbose netsh usage dumps don't flood the UI.
func firstErrorLine(out string, err error) string {
	for _, line := range strings.Split(out, "\n") {
		if trimmed := strings.TrimSpace(line); trimmed != "" {
			return trimmed
		}
	}
	if err != nil {
		return err.Error()
	}
	return "неизвестная ошибка"
}
