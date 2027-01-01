//go:build windows

package main

import (
	"fmt"
	"os/exec"
	"time"
)

func installDownloadedUpdate(installerPath string, _ AppPaths) (string, error) {
	cmd := exec.Command(installerPath)
	if err := cmd.Start(); err != nil {
		return "", fmt.Errorf("не удалось запустить установщик обновления: %w", err)
	}
	go func() {
		time.Sleep(600 * time.Millisecond)
		quitDesktopAppNow()
	}()
	return "Установщик обновления запущен…", nil
}
