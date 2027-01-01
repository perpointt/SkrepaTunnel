//go:build linux

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

func installDownloadedUpdate(pkgPath string, _ AppPaths) (string, error) {
	if !strings.HasSuffix(strings.ToLower(pkgPath), ".deb") {
		return fmt.Sprintf("Обновление скачано в %s", pkgPath), nil
	}

	// Ensure _apt sandbox user can read the temporary directory and .deb file
	_ = os.Chmod(filepath.Dir(pkgPath), 0o755)
	_ = os.Chmod(pkgPath, 0o644)

	pkexecPath, err := exec.LookPath("pkexec")
	if err != nil {
		return "", fmt.Errorf("Обновление скачано в %s. Установи вручную: sudo apt install -y %q", pkgPath, pkgPath)
	}

	cmd := exec.Command(pkexecPath, "apt-get", "install", "-y", "--allow-downgrades", pkgPath)
	if out, err := cmd.CombinedOutput(); err != nil {
		txt := strings.TrimSpace(string(out))
		if strings.Contains(txt, "dismissed") || strings.Contains(txt, "126") {
			return "", fmt.Errorf("Обновление отменено")
		}
		// Fallback to dpkg -i if apt-get rejects local file path
		cmd2 := exec.Command(pkexecPath, "dpkg", "-i", pkgPath)
		if out2, err2 := cmd2.CombinedOutput(); err2 != nil {
			return "", fmt.Errorf("ошибка установки .deb: %s", extractLastLine(string(out2)))
		}
	}

	_ = exec.Command("/bin/bash", "-c", "sleep 1 && nohup /usr/bin/skrepatunnel --elevated-relaunch >/dev/null 2>&1 &").Start()
	go func() {
		time.Sleep(400 * time.Millisecond)
		quitDesktopAppNow()
	}()
	return "Обновление установлено — перезапускаем SkrepaTunnel…", nil
}
