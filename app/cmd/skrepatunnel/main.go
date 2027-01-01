package main

import (
	"embed"
	"encoding/json"
	"flag"
	"fmt"
	"io/fs"
	"net"
	"net/http"
	"os"
	"runtime"
	"strings"
)

// Lock main goroutine to the OS main thread (m=0) before any scheduling occurs.
// Required by macOS AppKit/Cocoa, GTK3 on Linux, and Win32 GUI on Windows.
func init() {
	runtime.LockOSThread()
}

//go:embed ui/*
var embeddedUI embed.FS

func main() {
	versionFlag := flag.Bool("version", false, "Print SkrepaTunnel version and exit")
	dataDirFlag := flag.String("data-dir", "", "Override SkrepaTunnel data directory")
	buildConfigFlag := flag.Bool("build-config", false, "Build and validate sing-box configs and exit")
	listProfilesFlag := flag.Bool("list-profiles", false, "List enabled server profiles as index|name and exit")
	directDNSFlag := flag.String("direct-dns", "", "Direct DNS IP for --build-config")
	singboxFlag := flag.String("singbox", "", "Override sing-box binary path")
	outClientFlag := flag.String("out-client", "", "Override client-config.json output path for --build-config")
	outTestFlag := flag.String("out-test", "", "Override client-socks-test.json output path for --build-config")
	cacheDBFlag := flag.String("cache-db", "", "Override sing-box-cache.db path for --build-config")
	emergencyOffFlag := flag.Bool("emergency-off", false, "Stop VPN, disable Kill Switch, flush DNS and exit")
	elevatedRelaunchFlag := flag.Bool("elevated-relaunch", false, "Internal flag used after elevation")

	// Strip macOS LaunchServices legacy -psn_* arguments before flag.Parse().
	filteredArgs := make([]string, 0, len(os.Args))
	filteredArgs = append(filteredArgs, os.Args[0])
	for _, a := range os.Args[1:] {
		if strings.HasPrefix(a, "-psn_") {
			continue
		}
		filteredArgs = append(filteredArgs, a)
	}
	os.Args = filteredArgs
	flag.Parse()

	if *versionFlag {
		fmt.Printf("SkrepaTunnel v%s (%s/%s)\n", AppVersion, runtime.GOOS, runtime.GOARCH)
		return
	}

	paths := ResolvePaths(*dataDirFlag)
	if *singboxFlag != "" {
		paths.Singbox = *singboxFlag
	}
	if *outClientFlag != "" {
		paths.ClientCfgOverride = *outClientFlag
	}
	if *outTestFlag != "" {
		paths.TestCfgOverride = *outTestFlag
	}
	if *cacheDBFlag != "" {
		paths.CacheDBOverride = *cacheDBFlag
	}

	if *emergencyOffFlag {
		ctl := NewSystemController(paths)
		if err := ctl.EmergencyOff(); err != nil {
			fmt.Fprintf(os.Stderr, "ERROR: %v\n", err)
			os.Exit(1)
		}
		fmt.Println("OK: Emergency reset complete — VPN stopped, Kill Switch cleared, DNS flushed.")
		return
	}

	if *listProfilesFlag {
		data, err := os.ReadFile(paths.ProfilesPath())
		if err != nil {
			os.Exit(0)
		}
		var pf ProfilesFile
		if json.Unmarshal(data, &pf) != nil {
			os.Exit(0)
		}
		idx := 0
		for _, p := range pf.Profiles {
			if p.Enabled {
				fmt.Printf("%d|%s\n", idx, p.Name)
				idx++
				if idx >= 6 {
					break
				}
			}
		}
		return
	}

	if *buildConfigFlag {
		if err := BootstrapDataDirectory(paths); err != nil {
			fmt.Fprintf(os.Stderr, "ERROR: %v\n", err)
			os.Exit(1)
		}
		pCount, rsCount, err := BuildConfigs(paths, *directDNSFlag, paths.Singbox)
		if err != nil {
			fmt.Fprintf(os.Stderr, "ERROR: %v\n", err)
			os.Exit(1)
		}
		fmt.Printf("OK: sing-box configs validated (%d profiles, %d rule_sets)\n", pCount, rsCount)
		return
	}

	lockHandle, ok := AcquireSingleInstance(paths.DataDir, *elevatedRelaunchFlag)
	if !ok {
		return
	}
	defer ReleaseSingleInstance(lockHandle)

	state := NewAppState(paths)
	state.StartPolling()
	defer state.StopPolling()

	uiSubFS, err := fs.Sub(embeddedUI, "ui")
	if err != nil {
		fmt.Fprintf(os.Stderr, "ERROR: embedded UI missing: %v\n", err)
		os.Exit(1)
	}

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fmt.Fprintf(os.Stderr, "ERROR: cannot bind loopback UI server: %v\n", err)
		os.Exit(1)
	}
	defer ln.Close()

	baseURL := fmt.Sprintf("http://%s/", ln.Addr().String())
	token := RandomHex(24)

	onElevate, onPickApp, runUI := RunDesktopUI(baseURL, state, paths)

	srv := &http.Server{
		Handler: state.HTTPHandler(token, uiSubFS, onElevate, onPickApp),
	}
	go func() {
		_ = srv.Serve(ln)
	}()

	runUI()
	_ = srv.Close()
}
