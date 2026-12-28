//go:build !windows

package main

import (
	"fmt"
	"os"
	"os/signal"
	"syscall"
)

func RunDesktopUI(url string, _ *AppState, _ AppPaths) (onElevate func() error, onPickExe func() (string, error), run func()) {
	run = func() {
		fmt.Printf("SkrepaTunnel UI preview running at %s (Ctrl+C to stop)\n", url)
		sig := make(chan os.Signal, 1)
		signal.Notify(sig, os.Interrupt, syscall.SIGTERM)
		<-sig
	}
	return nil, nil, run
}
