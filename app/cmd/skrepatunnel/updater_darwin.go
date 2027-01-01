//go:build darwin

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

func installDownloadedUpdate(archivePath string, paths AppPaths) (string, error) {
	lower := strings.ToLower(archivePath)
	if strings.HasSuffix(lower, ".dmg") {
		if err := exec.Command("/usr/bin/open", archivePath).Start(); err != nil {
			return "", fmt.Errorf("не удалось открыть образ обновления: %w", err)
		}
		return "Образ .dmg открыт — перетащи SkrepaTunnel.app в Applications", nil
	}

	stageDir := filepath.Join(filepath.Dir(archivePath), "extracted")
	if err := os.MkdirAll(stageDir, 0o700); err != nil {
		return "", err
	}
	if out, err := exec.Command("/usr/bin/ditto", "-x", "-k", archivePath, stageDir).CombinedOutput(); err != nil {
		return "", fmt.Errorf("не удалось распаковать обновление: %s", strings.TrimSpace(string(out)))
	}

	newApp := filepath.Join(stageDir, "SkrepaTunnel.app")
	if _, err := os.Stat(newApp); err != nil {
		return "", fmt.Errorf("в архиве не найден SkrepaTunnel.app")
	}

	targetApp := paths.AppBundle
	if targetApp == "" || !strings.HasSuffix(targetApp, ".app") {
		targetApp = "/Applications/SkrepaTunnel.app"
	}

	// Replace existing bundle (fallback to osascript admin prompt if /Applications isn't writable)
	installCmd := fmt.Sprintf(
		"rm -rf '%s' && ditto '%s' '%s' && xattr -dr com.apple.quarantine '%s' 2>/dev/null || true",
		escapeSingleQuotes(targetApp),
		escapeSingleQuotes(newApp),
		escapeSingleQuotes(targetApp),
		escapeSingleQuotes(targetApp),
	)
	if err := exec.Command("/bin/bash", "-c", installCmd).Run(); err != nil {
		appleScript := fmt.Sprintf(`do shell script "%s" with administrator privileges`, escapeAppleScript(installCmd))
		if out, err2 := exec.Command("/usr/bin/osascript", "-e", appleScript).CombinedOutput(); err2 != nil {
			txt := strings.TrimSpace(string(out))
			if strings.Contains(txt, "-128") || strings.Contains(strings.ToLower(txt), "cancel") {
				return "", fmt.Errorf("Обновление отменено")
			}
			return "", fmt.Errorf("не удалось заменить %s: %s", targetApp, txt)
		}
	}

	// Relaunch new version cleanly after quitting current instance; --elevated-relaunch makes it wait for the lock
	relaunch := fmt.Sprintf("sleep 1 && open -n '%s' --args --elevated-relaunch", escapeSingleQuotes(targetApp))
	_ = exec.Command("/bin/bash", "-c", relaunch).Start()

	go func() {
		time.Sleep(400 * time.Millisecond)
		quitDesktopAppNow()
	}()
	return "Обновление установлено — перезапускаем SkrepaTunnel…", nil
}
