//go:build darwin

package main

/*
#cgo CFLAGS: -x objective-c -fobjc-arc
#cgo LDFLAGS: -framework Cocoa -framework WebKit

#include <stdlib.h>

extern void skrepa_darwin_run(const char *url);
extern void skrepa_darwin_update_tray(int vpn_on, int ks_on, const char *subtitle);
extern char* skrepa_darwin_pick_app(void);
extern void skrepa_darwin_notify_existing(void);
extern void skrepa_darwin_quit_now(void);
*/
import "C"

import (
	"runtime"
	"sync"
	"unsafe"
)

var (
	darwinMu    sync.Mutex
	darwinState *AppState
)

func notifyExistingInstance(_ string) {
	C.skrepa_darwin_notify_existing()
}

//export goDarwinNeedsStopOnQuit
func goDarwinNeedsStopOnQuit() C.int {
	darwinMu.Lock()
	st := darwinState
	darwinMu.Unlock()
	if st != nil && st.NeedsStopOnQuit() {
		return 1
	}
	return 0
}

//export goDarwinToggleVPN
func goDarwinToggleVPN() {
	darwinMu.Lock()
	st := darwinState
	darwinMu.Unlock()
	if st == nil {
		return
	}
	go func() {
		_, _ = st.ToggleVPN()
	}()
}

//export goDarwinToggleKS
func goDarwinToggleKS() {
	darwinMu.Lock()
	st := darwinState
	darwinMu.Unlock()
	if st == nil {
		return
	}
	go func() {
		cur := st.RefreshStatus()
		_, _ = st.SetKillSwitch(!cur.KillSwitchEnabled)
	}()
}

//export goDarwinEmergencyReset
func goDarwinEmergencyReset() {
	darwinMu.Lock()
	st := darwinState
	darwinMu.Unlock()
	if st == nil {
		return
	}
	go func() {
		_, _ = st.EmergencyReset()
	}()
}

//export goDarwinStopBeforeQuit
func goDarwinStopBeforeQuit() {
	darwinMu.Lock()
	st := darwinState
	darwinMu.Unlock()
	if st == nil {
		return
	}
	_, _ = st.EmergencyReset()
}

func updateDarwinTray(state *AppState) {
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
	C.skrepa_darwin_update_tray(vpnOn, ksOn, cSub)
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
		cRes := C.skrepa_darwin_pick_app()
		if cRes == nil {
			return "", nil
		}
		defer C.free(unsafe.Pointer(cRes))
		return C.GoString(cRes), nil
	}

	run = func() {
		runtime.LockOSThread()
		defer runtime.UnlockOSThread()

		darwinMu.Lock()
		darwinState = state
		darwinMu.Unlock()

		state.SetOnStateChanged(func() {
			updateDarwinTray(state)
		})
		go func() {
			updateDarwinTray(state)
		}()

		cURL := C.CString(url)
		defer C.free(unsafe.Pointer(cURL))
		C.skrepa_darwin_run(cURL)
	}

	return onElevate, onPickApp, run
}

func quitDesktopAppNow() {
	C.skrepa_darwin_quit_now()
}
