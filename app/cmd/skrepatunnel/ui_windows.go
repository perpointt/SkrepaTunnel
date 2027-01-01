//go:build windows

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sync/atomic"
	"unsafe"

	"github.com/jchv/go-webview2"
	"golang.org/x/sys/windows"
)

var (
	globalOrigWndProc uintptr
	globalTray        *trayManager
	globalState       *AppState
	globalWebView     webview2.WebView
	globalExplicitQ   atomic.Bool
	globalClosing     atomic.Bool
)

func ReleaseSingleInstance(h windows.Handle) {
	if h != 0 {
		_ = windows.CloseHandle(h)
	}
}

func subclassWndProc(hwnd, msg, wParam, lParam uintptr) uintptr {
	switch msg {
	case wmClose:
		if !globalExplicitQ.Load() {
			// Hide window to System Tray; keep VPN running
			_, _, _ = procShowWindow.Call(hwnd, swHide)
			return 0
		}
		if globalTray != nil {
			globalTray.Remove()
		}
		r, _, _ := procCallWindowProcW.Call(globalOrigWndProc, hwnd, msg, wParam, lParam)
		return r

	case wmQueryEndSession:
		return 1

	case wmEndSession:
		if wParam != 0 {
			globalExplicitQ.Store(true)
			if globalTray != nil {
				globalTray.Remove()
			}
			if globalState != nil {
				// Disable Kill Switch as well on shutdown/logoff so the next Windows boot
				// is never locked out of the network without SkrepaTunnel running.
				_ = globalState.ctl.EmergencyOff()
			}
		}
		return 0

	case wmShowMain:
		showAndFocusWindow(hwnd)
		return 0

	case wmTrayIcon:
		switch lParam {
		case wmLButtonUp, wmLButtonDblClk:
			showAndFocusWindow(hwnd)
		case wmRButtonUp, wmContextMenu:
			if globalTray != nil {
				globalTray.ShowContextMenu()
			}
		}
		return 0

	case wmCommand:
		cmdID := uint32(wParam & 0xffff)
		if globalTray != nil && globalTray.HandleCommand(cmdID) {
			return 0
		}
	}

	r, _, _ := procCallWindowProcW.Call(globalOrigWndProc, hwnd, msg, wParam, lParam)
	return r
}

func requestExplicitQuit(hwnd uintptr, state *AppState, terminate func()) {
	if globalClosing.Swap(true) {
		return
	}
	go func() {
		defer globalClosing.Store(false)
		needsStop := state.NeedsStopOnQuit()
		if needsStop {
			if !confirmQuitDialog(hwnd) {
				return
			}
			_, _ = state.EmergencyReset()
		}
		globalExplicitQ.Store(true)
		terminate()
	}()
}

// RunDesktopUI runs the native Windows WebView2 window + System Tray on the main OS thread.
func RunDesktopUI(url string, state *AppState, paths AppPaths) (onElevate func() error, onPickExe func() (string, error), run func()) {
	var mainHwnd atomic.Uintptr

	onPickExe = func() (string, error) {
		return PickExeDialog(mainHwnd.Load())
	}

	onElevate = func() error {
		if err := ElevateSelf(paths.DataDir); err != nil {
			return err
		}
		go func() {
			globalExplicitQ.Store(true)
			if globalTray != nil {
				globalTray.Remove()
			}
			if globalWebView != nil {
				globalWebView.Dispatch(func() {
					globalWebView.Destroy()
				})
			} else {
				os.Exit(0)
			}
		}()
		return nil
	}

	run = func() {
		runtime.LockOSThread()
		defer runtime.UnlockOSThread()

		globalState = state

		localAppData := os.Getenv("LOCALAPPDATA")
		if localAppData == "" {
			localAppData = paths.DataDir
		}
		// Keep separate WebView2 user-data dirs for elevated vs standard runs so admin-owned files
		// never block subsequent non-elevated launches.
		wvSubdir := "WebView2"
		if IsWindowsAdmin() {
			wvSubdir = "WebView2-admin"
		}
		wvDataPath := filepath.Join(localAppData, "SkrepaTunnel", wvSubdir)
		_ = os.MkdirAll(wvDataPath, 0o700)

		w := webview2.NewWithOptions(webview2.WebViewOptions{
			Debug:     os.Getenv("SKREPA_DEBUG") == "1",
			AutoFocus: true,
			DataPath:  wvDataPath,
			WindowOptions: webview2.WindowOptions{
				Title:  "SkrepaTunnel",
				Width:  1020,
				Height: 720,
				IconId: 1,
				Center: true,
			},
		})

		if w == nil {
			// Fallback if WebView2 Runtime is unavailable on an older Windows 10 machine
			runBrowserFallback(url, state)
			return
		}

		globalWebView = w
		defer w.Destroy()

		w.SetSize(880, 620, webview2.HintMin)
		hwnd := uintptr(w.Window())
		mainHwnd.Store(hwnd)
		AllowWindowMessageFromLowerIL(hwnd, wmShowMain)

		// Subclass HWND so WM_CLOSE hides to tray and WM_TRAYICON works seamlessly
		cb := windows.NewCallback(subclassWndProc)
		prevProc, _, _ := procSetWindowLongPtrW.Call(hwnd, ^uintptr(3), cb) // GWLP_WNDPROC = -4
		globalOrigWndProc = prevProc

		globalTray = newTrayManager(
			hwnd,
			state,
			func() { showAndFocusWindow(hwnd) },
			func() {
				requestExplicitQuit(hwnd, state, func() {
					w.Dispatch(func() {
						if globalTray != nil {
							globalTray.Remove()
						}
						_, _, _ = procDestroyWindow.Call(hwnd)
					})
				})
			},
		)
		defer globalTray.Remove()

		state.SetOnStateChanged(func() {
			if globalTray != nil {
				globalTray.UpdateTooltip()
			}
		})

		w.Navigate(url)
		w.Run()
	}

	return onElevate, onPickExe, run
}

// Fallback launcher if Microsoft Edge WebView2 Runtime isn't installed:
// opens Edge/Chrome in standalone --app window mode (or default browser).
func runBrowserFallback(url string, state *AppState) {
	openAppBrowser(url)

	// Keep a minimal hidden Win32 window for the System Tray
	var hinst windows.Handle
	_ = windows.GetModuleHandleEx(0, nil, &hinst)
	className, _ := windows.UTF16PtrFromString("SkrepaTunnelTrayOnly")
	title, _ := windows.UTF16PtrFromString("SkrepaTunnel")

	var hwnd uintptr
	var tray *trayManager

	wndProc := windows.NewCallback(func(h, msg, wp, lp uintptr) uintptr {
		switch msg {
		case wmTrayIcon:
			switch lp {
			case wmLButtonUp, wmLButtonDblClk:
				openAppBrowser(url)
			case wmRButtonUp, wmContextMenu:
				if tray != nil {
					tray.ShowContextMenu()
				}
			}
			return 0
		case wmShowMain:
			openAppBrowser(url)
			return 0
		case wmCommand:
			if tray != nil && tray.HandleCommand(uint32(wp&0xffff)) {
				return 0
			}
		case wmDestroy:
			modUser32.NewProc("PostQuitMessage").Call(0)
			return 0
		}
		r, _, _ := modUser32.NewProc("DefWindowProcW").Call(h, msg, wp, lp)
		return r
	})

	type wndClassExW struct {
		CbSize        uint32
		Style         uint32
		LpfnWndProc   uintptr
		CbClsExtra    int32
		CbWndExtra    int32
		HInstance     windows.Handle
		HIcon         windows.Handle
		HCursor       windows.Handle
		HbrBackground windows.Handle
		LpszMenuName  *uint16
		LpszClassName *uint16
		HIconSm       windows.Handle
	}
	wc := wndClassExW{
		CbSize:        uint32(unsafe.Sizeof(wndClassExW{})),
		LpfnWndProc:   wndProc,
		HInstance:     hinst,
		LpszClassName: className,
	}
	modUser32.NewProc("RegisterClassExW").Call(uintptr(unsafe.Pointer(&wc)))
	hwnd, _, _ = modUser32.NewProc("CreateWindowExW").Call(
		0, uintptr(unsafe.Pointer(className)), uintptr(unsafe.Pointer(title)),
		0, 0, 0, 0, 0, 0, 0, uintptr(hinst), 0,
	)
	AllowWindowMessageFromLowerIL(hwnd, wmShowMain)

	tray = newTrayManager(
		hwnd,
		state,
		func() { openAppBrowser(url) },
		func() {
			requestExplicitQuit(hwnd, state, func() {
				tray.Remove()
				_, _, _ = procPostMessageW.Call(hwnd, wmDestroy, 0, 0)
			})
		},
	)
	defer tray.Remove()

	state.SetOnStateChanged(func() { tray.UpdateTooltip() })

	type winMsg struct {
		Hwnd    uintptr
		Message uint32
		WParam  uintptr
		LParam  uintptr
		Time    uint32
		Pt      point
	}
	var m winMsg
	getMsg := modUser32.NewProc("GetMessageW")
	transMsg := modUser32.NewProc("TranslateMessage")
	dispMsg := modUser32.NewProc("DispatchMessageW")
	for {
		ret, _, _ := getMsg.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		if int32(ret) <= 0 {
			break
		}
		transMsg.Call(uintptr(unsafe.Pointer(&m)))
		dispMsg.Call(uintptr(unsafe.Pointer(&m)))
	}
}

func quitDesktopAppNow() {
	globalExplicitQ.Store(true)
	if globalTray != nil {
		globalTray.Remove()
	}
	if globalWebView != nil {
		globalWebView.Dispatch(func() {
			globalWebView.Destroy()
		})
	} else {
		os.Exit(0)
	}
}

func openAppBrowser(url string) {
	candidates := []string{
		filepath.Join(os.Getenv("ProgramFiles(x86)"), "Microsoft", "Edge", "Application", "msedge.exe"),
		filepath.Join(os.Getenv("ProgramFiles"), "Microsoft", "Edge", "Application", "msedge.exe"),
		filepath.Join(os.Getenv("ProgramFiles"), "Google", "Chrome", "Application", "chrome.exe"),
	}
	for _, exe := range candidates {
		if _, err := os.Stat(exe); err == nil {
			cmd := exec.Command(exe, fmt.Sprintf("--app=%s", url), "--window-size=1020,720")
			hideCmdWindow(cmd)
			if cmd.Start() == nil {
				return
			}
		}
	}
	verb, _ := windows.UTF16PtrFromString("open")
	target, _ := windows.UTF16PtrFromString(url)
	_, _, _ = procShellExecuteW.Call(0, uintptr(unsafe.Pointer(verb)), uintptr(unsafe.Pointer(target)), 0, 0, 1)
}
