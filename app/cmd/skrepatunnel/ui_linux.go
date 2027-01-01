//go:build linux

package main

/*
#cgo pkg-config: gtk+-3.0 webkit2gtk-4.1 ayatana-appindicator3-0.1

#include <stdlib.h>

extern void skrepa_linux_run(const char *url, const char *icon_path);
extern void skrepa_linux_update_tray(int vpn_on, int ks_on, const char *subtitle);
extern void skrepa_linux_show_window(void);
extern char* skrepa_linux_pick_app(void);
extern void skrepa_linux_quit_now(void);
*/
import "C"

import (
	"os"
	"os/signal"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"unsafe"
)

var (
	linuxMu    sync.Mutex
	linuxState *AppState
)

func notifyExistingInstance(dataDir string) {
	if dataDir == "" {
		dataDir = ResolvePaths("").DataDir
	}
	raw, err := os.ReadFile(filepath.Join(dataDir, "skrepatunnel.pid"))
	if err != nil {
		return
	}
	pid, err := strconv.Atoi(strings.TrimSpace(string(raw)))
	if err == nil && pid > 1 {
		_ = syscall.Kill(pid, syscall.SIGUSR1)
	}
}

//export goLinuxNeedsStopOnQuit
func goLinuxNeedsStopOnQuit() C.int {
	linuxMu.Lock()
	st := linuxState
	linuxMu.Unlock()
	if st != nil && st.NeedsStopOnQuit() {
		return 1
	}
	return 0
}

//export goLinuxToggleVPN
func goLinuxToggleVPN() {
	linuxMu.Lock()
	st := linuxState
	linuxMu.Unlock()
	if st == nil {
		return
	}
	go func() {
		_, _ = st.ToggleVPN()
	}()
}

//export goLinuxToggleKS
func goLinuxToggleKS() {
	linuxMu.Lock()
	st := linuxState
	linuxMu.Unlock()
	if st == nil {
		return
	}
	go func() {
		cur := st.RefreshStatus()
		_, _ = st.SetKillSwitch(!cur.KillSwitchEnabled)
	}()
}

//export goLinuxEmergencyReset
func goLinuxEmergencyReset() {
	linuxMu.Lock()
	st := linuxState
	linuxMu.Unlock()
	if st == nil {
		return
	}
	go func() {
		_, _ = st.EmergencyReset()
	}()
}

//export goLinuxStopBeforeQuit
func goLinuxStopBeforeQuit() {
	linuxMu.Lock()
	st := linuxState
	linuxMu.Unlock()
	if st == nil {
		return
	}
	_, _ = st.EmergencyReset()
}

func updateLinuxTray(state *AppState) {
	snap := state.Snapshot()
	vpnOn := C.int(0)
	if snap.Status.VpnRunning {
		vpnOn = 1
	}
	ksOn := C.int(0)
	if snap.Status.KillSwitchEnabled {
		ksOn = 1
	}
	sub := "Отключено"
	if snap.Status.VpnRunning {
		sub = "Подключено · " + state.ProfileDisplayName(snap.ActiveOutboundTag)
	} else if snap.Status.KillSwitchEnabled {
		sub = "Kill Switch активен"
	}
	cSub := C.CString(sub)
	defer C.free(unsafe.Pointer(cSub))
	C.skrepa_linux_update_tray(vpnOn, ksOn, cSub)
}

func resolveLinuxIconPath(paths AppPaths) string {
	candidates := []string{
		"/usr/share/icons/hicolor/256x256/apps/skrepatunnel.png",
		filepath.Join(paths.BundledDir(), "skrepatunnel.png"),
		filepath.Join(paths.ExeDir, "skrepatunnel.png"),
		filepath.Join(paths.BundledDir(), "icon.png"),
		filepath.Join(paths.ExeDir, "icon.png"),
	}
	for _, p := range candidates {
		if _, err := os.Stat(p); err == nil {
			return p
		}
	}
	return ""
}

func RunDesktopUI(url string, state *AppState, paths AppPaths) (onElevate func() error, onPickApp func() (string, error), run func()) {
	onElevate = func() error {
		if err := state.ctl.SetupSystem(); err != nil {
			return err
		}
		state.RefreshStatus()
		return nil
	}

	onPickApp = func() (string, error) {
		cRes := C.skrepa_linux_pick_app()
		if cRes == nil {
			return "", nil
		}
		defer C.free(unsafe.Pointer(cRes))
		return C.GoString(cRes), nil
	}

	run = func() {
		runtime.LockOSThread()
		defer runtime.UnlockOSThread()

		linuxMu.Lock()
		linuxState = state
		linuxMu.Unlock()

		// Write PID so a second launch can signal SIGUSR1 to show this window
		pidFile := filepath.Join(paths.DataDir, "skrepatunnel.pid")
		_ = os.WriteFile(pidFile, []byte(strconv.Itoa(os.Getpid())), 0o600)
		defer os.Remove(pidFile)

		sigCh := make(chan os.Signal, 2)
		signal.Notify(sigCh, syscall.SIGUSR1, os.Interrupt, syscall.SIGTERM)
		go func() {
			for sig := range sigCh {
				if sig == syscall.SIGUSR1 {
					C.skrepa_linux_show_window()
				} else {
					C.skrepa_linux_quit_now()
					return
				}
			}
		}()

		state.SetOnStateChanged(func() {
			updateLinuxTray(state)
		})
		go func() {
			updateLinuxTray(state)
		}()

		cURL := C.CString(url)
		defer C.free(unsafe.Pointer(cURL))
		cIcon := C.CString(resolveLinuxIconPath(paths))
		defer C.free(unsafe.Pointer(cIcon))
		C.skrepa_linux_run(cURL, cIcon)
	}

	return onElevate, onPickApp, run
}

func quitDesktopAppNow() {
	C.skrepa_linux_quit_now()
}
