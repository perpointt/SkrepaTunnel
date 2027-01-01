//go:build windows

package main

import (
	"fmt"
	"path/filepath"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

func installDownloadedUpdate(installerPath string, _ AppPaths) (string, error) {
	// Use ShellExecuteW("open") instead of exec.Command/CreateProcessW because the NSIS
	// Setup installer requires elevation (RequestExecutionLevel admin) and CreateProcessW
	// fails with ERROR_ELEVATION_REQUIRED (740) when SkrepaTunnel isn't elevated.
	verb, err := windows.UTF16PtrFromString("open")
	if err != nil {
		return "", err
	}
	file, err := windows.UTF16PtrFromString(installerPath)
	if err != nil {
		return "", err
	}
	dir, err := windows.UTF16PtrFromString(filepath.Dir(installerPath))
	if err != nil {
		return "", err
	}

	ret, _, callErr := procShellExecuteW.Call(
		0,
		uintptr(unsafe.Pointer(verb)),
		uintptr(unsafe.Pointer(file)),
		0,
		uintptr(unsafe.Pointer(dir)),
		1, // SW_SHOWNORMAL
	)
	if ret <= 32 {
		if ret == 5 || ret == 1223 {
			return "", fmt.Errorf("Установка обновления отменена пользователем")
		}
		return "", fmt.Errorf("не удалось запустить установщик обновления (код %d: %v)", ret, callErr)
	}

	go func() {
		time.Sleep(600 * time.Millisecond)
		quitDesktopAppNow()
	}()
	return "Установщик обновления запущен…", nil
}
