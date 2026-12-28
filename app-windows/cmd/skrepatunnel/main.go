package main

import (
	"embed"
	"flag"
	"fmt"
	"io/fs"
	"net"
	"net/http"
	"os"
)

//go:embed ui/*
var embeddedUI embed.FS

func main() {
	dataDirFlag := flag.String("data-dir", "", "Override SkrepaTunnel data directory")
	buildConfigFlag := flag.Bool("build-config", false, "Build and validate sing-box configs and exit")
	directDNSFlag := flag.String("direct-dns", "", "Direct DNS IP for --build-config")
	singboxFlag := flag.String("singbox", "", "Override sing-box binary path")
	emergencyOffFlag := flag.Bool("emergency-off", false, "Stop VPN, disable Kill Switch, flush DNS and exit")
	elevatedRelaunchFlag := flag.Bool("elevated-relaunch", false, "Internal flag used after UAC elevation")
	flag.Parse()

	paths := ResolvePaths(*dataDirFlag)
	if *singboxFlag != "" {
		paths.Singbox = *singboxFlag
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

	mutexHandle, ok := AcquireSingleInstance(*elevatedRelaunchFlag)
	if !ok {
		return
	}
	defer ReleaseSingleInstance(mutexHandle)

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

	onElevate, onPickExe, runUI := RunDesktopUI(baseURL, state, paths)

	srv := &http.Server{
		Handler: state.HTTPHandler(token, uiSubFS, onElevate, onPickExe),
	}
	go func() {
		_ = srv.Serve(ln)
	}()

	runUI()
	_ = srv.Close()
}
