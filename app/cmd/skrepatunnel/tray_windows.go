//go:build windows

package main

import (
	"fmt"
	"runtime"
	"sync"
	"time"
	"unicode/utf16"
	"unsafe"

	"golang.org/x/sys/windows"
)

const (
	wmClose           = 0x0010
	wmDestroy         = 0x0002
	wmCommand         = 0x0111
	wmQueryEndSession = 0x0011
	wmEndSession      = 0x0016
	wmApp             = 0x8000
	wmTrayIcon        = wmApp + 101
	wmShowMain        = wmApp + 102
	wmLButtonUp       = 0x0202
	wmLButtonDblClk   = 0x0203
	wmRButtonUp       = 0x0205
	wmContextMenu     = 0x007B

	swHide    = 0
	swShow    = 5
	swRestore = 9

	nimAdd    = 0x00000000
	nimModify = 0x00000001
	nimDelete = 0x00000002

	nifMessage = 0x00000001
	nifIcon    = 0x00000002
	nifTip     = 0x00000004

	mfString    = 0x00000000
	mfGrayed    = 0x00000001
	mfDisabled  = 0x00000002
	mfChecked   = 0x00000008
	mfPopup     = 0x00000010
	mfSeparator = 0x00000800

	tpmRightButton = 0x0002
	tpmBottomAlign = 0x0020

	mbYesNo      = 0x00000004
	mbIconWarn   = 0x00000030
	mbDefButton2 = 0x00000100
	mbTopmost    = 0x00040000
	idYes        = 6

	ofnFileMustExist = 0x00001000
	ofnPathMustExist = 0x00000800
	ofnNoChangeDir   = 0x00000008

	imageIcon     = 1
	lrDefaultSize = 0x0040
	lrShared      = 0x8000
	gwlpWndProc   = -4

	cmdToggleVPN = 1001
	cmdToggleKS  = 1002
	cmdOpenMain  = 1003
	cmdEmergency = 1004
	cmdQuit      = 1005
	cmdServerMin = 2000
)

var (
	modUser32                = windows.NewLazySystemDLL("user32.dll")
	modComdlg32              = windows.NewLazySystemDLL("comdlg32.dll")
	procShellNotifyIconW     = modShell32.NewProc("Shell_NotifyIconW")
	procShowWindow           = modUser32.NewProc("ShowWindow")
	procSetForegroundWindow  = modUser32.NewProc("SetForegroundWindow")
	procIsIconic             = modUser32.NewProc("IsIconic")
	procCreatePopupMenu      = modUser32.NewProc("CreatePopupMenu")
	procDestroyMenu          = modUser32.NewProc("DestroyMenu")
	procAppendMenuW          = modUser32.NewProc("AppendMenuW")
	procTrackPopupMenu       = modUser32.NewProc("TrackPopupMenu")
	procGetCursorPos         = modUser32.NewProc("GetCursorPos")
	procPostMessageW         = modUser32.NewProc("PostMessageW")
	procDestroyWindow        = modUser32.NewProc("DestroyWindow")
	procMessageBoxW          = modUser32.NewProc("MessageBoxW")
	procLoadImageW           = modUser32.NewProc("LoadImageW")
	procSetWindowLongPtrW    = modUser32.NewProc("SetWindowLongPtrW")
	procCallWindowProcW      = modUser32.NewProc("CallWindowProcW")
	procFindWindowW              = modUser32.NewProc("FindWindowW")
	procChangeWindowMsgFilterEx  = modUser32.NewProc("ChangeWindowMessageFilterEx")
	procGetOpenFileNameW         = modComdlg32.NewProc("GetOpenFileNameW")
	procCommDlgExtendedError     = modComdlg32.NewProc("CommDlgExtendedError")

	pickExeMu sync.Mutex
)

type point struct {
	X int32
	Y int32
}

type notifyIconDataW struct {
	CbSize           uint32
	HWnd             uintptr
	UID              uint32
	UFlags           uint32
	UCallbackMessage uint32
	HIcon            uintptr
	SzTip            [128]uint16
	DwState          uint32
	DwStateMask      uint32
	SzInfo           [256]uint16
	UTimeoutOrVer    uint32
	SzInfoTitle      [64]uint16
	DwInfoFlags      uint32
	GuidItem         windows.GUID
	HBalloonIcon     uintptr
}

type openFileNameW struct {
	LStructSize       uint32
	HwndOwner         uintptr
	HInstance         uintptr
	LpstrFilter       *uint16
	LpstrCustomFilter *uint16
	NMaxCustFilter    uint32
	NFilterIndex      uint32
	LpstrFile         *uint16
	NMaxFile          uint32
	LpstrFileTitle    *uint16
	NMaxFileTitle     uint32
	LpstrInitialDir   *uint16
	LpstrTitle        *uint16
	Flags             uint32
	NFileOffset       uint16
	NFileExtension    uint16
	LpstrDefExt       *uint16
	LCustData         uintptr
	LpfnHook          uintptr
	LpTemplateName    *uint16
	PvReserved        unsafe.Pointer
	DwReserved        uint32
	FlagsEx           uint32
}

func loadAppIcon() uintptr {
	var hinst windows.Handle
	_ = windows.GetModuleHandleEx(0, nil, &hinst)
	// Resource icon ID 1 is embedded via scripts/gen_assets.py (.syso)
	icon, _, _ := procLoadImageW.Call(uintptr(hinst), 1, imageIcon, 0, 0, lrDefaultSize|lrShared)
	if icon == 0 {
		// Fallback to standard application icon (IDI_APPLICATION = 32512)
		icon, _, _ = procLoadImageW.Call(0, 32512, imageIcon, 0, 0, lrDefaultSize|lrShared)
	}
	return icon
}

func copyTip(dst *[128]uint16, s string) {
	u16, err := windows.UTF16FromString(s)
	if err != nil {
		return
	}
	n := len(u16)
	if n > len(dst) {
		n = len(dst)
	}
	copy(dst[:n], u16[:n])
	dst[len(dst)-1] = 0
}

type trayManager struct {
	hwnd             uintptr
	icon             uintptr
	added            bool
	state            *AppState
	serverTagsByCmd  map[uint32]string
	onOpenMainWindow func()
	onExplicitQuit   func()
}

func newTrayManager(hwnd uintptr, state *AppState, onOpen func(), onQuit func()) *trayManager {
	tm := &trayManager{
		hwnd:             hwnd,
		icon:             loadAppIcon(),
		state:            state,
		serverTagsByCmd:  map[uint32]string{},
		onOpenMainWindow: onOpen,
		onExplicitQuit:   onQuit,
	}
	tm.add()
	return tm
}

func (t *trayManager) tooltipText() string {
	snap := t.state.Snapshot()
	if snap.Status.VpnRunning && snap.Status.KillSwitchEnabled {
		return "SkrepaTunnel — Подключено · Kill Switch"
	}
	if snap.Status.VpnRunning {
		return "SkrepaTunnel — Подключено"
	}
	if snap.Status.KillSwitchEnabled {
		return "SkrepaTunnel — Kill Switch блокирует сеть"
	}
	return "SkrepaTunnel — Отключено"
}

func (t *trayManager) add() {
	var nid notifyIconDataW
	nid.CbSize = uint32(unsafe.Sizeof(nid))
	nid.HWnd = t.hwnd
	nid.UID = 1
	nid.UFlags = nifMessage | nifIcon | nifTip
	nid.UCallbackMessage = wmTrayIcon
	nid.HIcon = t.icon
	copyTip(&nid.SzTip, t.tooltipText())
	ret, _, _ := procShellNotifyIconW.Call(nimAdd, uintptr(unsafe.Pointer(&nid)))
	t.added = ret != 0
}

func (t *trayManager) UpdateTooltip() {
	if !t.added {
		return
	}
	var nid notifyIconDataW
	nid.CbSize = uint32(unsafe.Sizeof(nid))
	nid.HWnd = t.hwnd
	nid.UID = 1
	nid.UFlags = nifTip
	copyTip(&nid.SzTip, t.tooltipText())
	_, _, _ = procShellNotifyIconW.Call(nimModify, uintptr(unsafe.Pointer(&nid)))
}

func (t *trayManager) Remove() {
	if !t.added {
		return
	}
	var nid notifyIconDataW
	nid.CbSize = uint32(unsafe.Sizeof(nid))
	nid.HWnd = t.hwnd
	nid.UID = 1
	_, _, _ = procShellNotifyIconW.Call(nimDelete, uintptr(unsafe.Pointer(&nid)))
	t.added = false
}

func appendMenuText(menu uintptr, flags uintptr, id uintptr, text string) {
	u16, _ := windows.UTF16PtrFromString(text)
	_, _, _ = procAppendMenuW.Call(menu, flags, id, uintptr(unsafe.Pointer(u16)))
}

func (t *trayManager) ShowContextMenu() {
	snap := t.state.Snapshot()
	menu, _, _ := procCreatePopupMenu.Call()
	if menu == 0 {
		return
	}
	defer procDestroyMenu.Call(menu)

	t.serverTagsByCmd = map[uint32]string{}

	statusLine := "⚪ Отключено"
	if snap.Status.VpnRunning && snap.Status.KillSwitchEnabled {
		statusLine = "🟢 Подключено · Kill Switch"
	} else if snap.Status.VpnRunning {
		statusLine = "🟢 Подключено"
	} else if snap.Status.KillSwitchEnabled {
		statusLine = "🛡 Kill Switch блокирует сеть"
	}
	appendMenuText(menu, mfString|mfGrayed|mfDisabled, 0, statusLine)

	if snap.IPResult != nil && snap.Status.VpnRunning {
		appendMenuText(menu, mfString|mfGrayed|mfDisabled, 0, "IP: "+snap.IPResult.IP)
	}
	if snap.ActiveOutboundTag != "" && snap.Status.VpnRunning {
		appendMenuText(menu, mfString|mfGrayed|mfDisabled, 0, t.state.ProfileDisplayName(snap.ActiveOutboundTag))
	}

	_, _, _ = procAppendMenuW.Call(menu, mfSeparator, 0, 0)

	vpnLabel := "Включить VPN"
	if snap.Status.VpnRunning {
		vpnLabel = "Выключить VPN"
	}
	vpnFlags := uintptr(mfString)
	if snap.IsBusy || !snap.Status.IsAdmin {
		vpnFlags |= mfGrayed | mfDisabled
	}
	appendMenuText(menu, vpnFlags, cmdToggleVPN, vpnLabel)

	ksLabel := "Включить Kill Switch"
	if snap.Status.KillSwitchEnabled {
		ksLabel = "Выключить Kill Switch"
	}
	ksFlags := uintptr(mfString)
	if snap.IsBusy || !snap.Status.IsAdmin {
		ksFlags |= mfGrayed | mfDisabled
	}
	appendMenuText(menu, ksFlags, cmdToggleKS, ksLabel)

	if snap.Status.ClashApiUp && len(snap.AvailableOutbounds) > 0 {
		sub, _, _ := procCreatePopupMenu.Call()
		if sub != 0 {
			for idx, tag := range snap.AvailableOutbounds {
				cmdID := uint32(cmdServerMin + idx)
				t.serverTagsByCmd[cmdID] = tag
				fl := uintptr(mfString)
				if tag == snap.ActiveOutboundTag {
					fl |= mfChecked
				}
				appendMenuText(sub, fl, uintptr(cmdID), t.state.ProfileDisplayName(tag))
			}
			appendMenuText(menu, mfPopup, sub, "Сервер")
		}
	}

	_, _, _ = procAppendMenuW.Call(menu, mfSeparator, 0, 0)

	appendMenuText(menu, mfString, cmdOpenMain, "Открыть SkrepaTunnel")

	emFlags := uintptr(mfString)
	if !snap.Status.IsAdmin {
		emFlags |= mfGrayed | mfDisabled
	}
	appendMenuText(menu, emFlags, cmdEmergency, "Восстановить сеть")

	_, _, _ = procAppendMenuW.Call(menu, mfSeparator, 0, 0)
	appendMenuText(menu, mfString, cmdQuit, "Выйти")

	var pt point
	_, _, _ = procGetCursorPos.Call(uintptr(unsafe.Pointer(&pt)))
	_, _, _ = procSetForegroundWindow.Call(t.hwnd)
	_, _, _ = procTrackPopupMenu.Call(menu, tpmRightButton|tpmBottomAlign, uintptr(pt.X), uintptr(pt.Y), 0, t.hwnd, 0)
	_, _, _ = procPostMessageW.Call(t.hwnd, 0, 0, 0)
}

func (t *trayManager) HandleCommand(cmdID uint32) bool {
	switch cmdID {
	case cmdToggleVPN:
		go func() { _, _ = t.state.ToggleVPN() }()
		return true
	case cmdToggleKS:
		snap := t.state.Snapshot()
		go func() { _, _ = t.state.SetKillSwitch(!snap.Status.KillSwitchEnabled) }()
		return true
	case cmdOpenMain:
		if t.onOpenMainWindow != nil {
			t.onOpenMainWindow()
		}
		return true
	case cmdEmergency:
		go func() { _, _ = t.state.EmergencyReset() }()
		return true
	case cmdQuit:
		if t.onExplicitQuit != nil {
			t.onExplicitQuit()
		}
		return true
	default:
		if tag, ok := t.serverTagsByCmd[cmdID]; ok {
			go func() { _, _ = t.state.SelectOutbound(tag) }()
			return true
		}
	}
	return false
}

func confirmQuitDialog(hwnd uintptr) bool {
	title, _ := windows.UTF16PtrFromString("Выйти из SkrepaTunnel?")
	body, _ := windows.UTF16PtrFromString("При выходе VPN и Kill Switch будут полностью отключены, все фоновые процессы остановлены, а сеть вернётся в обычный режим.")
	ret, _, _ := procMessageBoxW.Call(
		hwnd,
		uintptr(unsafe.Pointer(body)),
		uintptr(unsafe.Pointer(title)),
		mbYesNo|mbIconWarn|mbDefButton2|mbTopmost,
	)
	return ret == idYes
}

// PickExeDialog opens a native Windows Open File dialog filtered to *.exe applications.
func PickExeDialog(ownerHwnd uintptr) (string, error) {
	if !pickExeMu.TryLock() {
		return "", nil
	}
	defer pickExeMu.Unlock()

	runtime.LockOSThread()
	defer runtime.UnlockOSThread()

	fileBuf := make([]uint16, 32768)
	// Filter string uses embedded NULs and trailing double-NUL:
	// "Приложения (*.exe)\0*.exe\0Все файлы (*.*)\0*.*\0\0"
	filterStr := "Приложения (*.exe)\x00*.exe\x00Все файлы (*.*)\x00*.*\x00\x00"
	filterU16 := encodeMultiSZ(filterStr)
	titleU16, _ := windows.UTF16PtrFromString("Выбери приложение (.exe)")

	var ofn openFileNameW
	ofn.LStructSize = uint32(unsafe.Sizeof(ofn))
	ofn.HwndOwner = ownerHwnd
	ofn.LpstrFilter = &filterU16[0]
	ofn.NFilterIndex = 1
	ofn.LpstrFile = &fileBuf[0]
	ofn.NMaxFile = uint32(len(fileBuf))
	ofn.LpstrTitle = titleU16
	ofn.Flags = ofnFileMustExist | ofnPathMustExist | ofnNoChangeDir

	ret, _, _ := procGetOpenFileNameW.Call(uintptr(unsafe.Pointer(&ofn)))
	runtime.KeepAlive(filterU16)
	runtime.KeepAlive(titleU16)
	runtime.KeepAlive(fileBuf)

	if ret == 0 {
		code, _, _ := procCommDlgExtendedError.Call()
		if code != 0 {
			return "", fmt.Errorf("Ошибка выбора файла Windows: 0x%X", code)
		}
		return "", nil
	}
	return windows.UTF16ToString(fileBuf), nil
}

func encodeMultiSZ(s string) []uint16 {
	out := utf16.Encode([]rune(s))
	if len(out) == 0 || out[len(out)-1] != 0 {
		out = append(out, 0)
	}
	if len(out) < 2 || out[len(out)-2] != 0 {
		out = append(out, 0)
	}
	return out
}

// AllowWindowMessageFromLowerIL permits wmShowMain to cross Windows UIPI from a
// non-elevated shortcut launch into an elevated SkrepaTunnel window.
func AllowWindowMessageFromLowerIL(hwnd uintptr, msg uint32) {
	if hwnd == 0 {
		return
	}
	const msgfltAllow = 1
	_, _, _ = procChangeWindowMsgFilterEx.Call(hwnd, uintptr(msg), msgfltAllow, 0)
}

// AcquireSingleInstance acquires a named mutex; if already running (and not an elevated relaunch),
// wakes up the existing window and returns (0, false). During elevated relaunch, waits briefly
// for the non-elevated predecessor to exit and then acquires the mutex so duplicates are prevented.
func AcquireSingleInstance(_ string, elevatedRelaunch bool) (windows.Handle, bool) {
	name, _ := windows.UTF16PtrFromString("Local\\SkrepaTunnelSingleInstanceMutex")
	attempts := 1
	if elevatedRelaunch {
		attempts = 15 // up to ~3s for predecessor to exit
	}
	for i := 0; i < attempts; i++ {
		h, err := windows.CreateMutex(nil, false, name)
		if err == windows.ERROR_ALREADY_EXISTS {
			if h != 0 {
				_ = windows.CloseHandle(h)
			}
			if elevatedRelaunch && i < attempts-1 {
				time.Sleep(200 * time.Millisecond)
				continue
			}
			if !elevatedRelaunch {
				wakeExistingWindow()
				return 0, false
			}
			return 0, true
		}
		if err != nil {
			return 0, true
		}
		return h, true
	}
	return 0, true
}

func wakeExistingWindow() {
	title, _ := windows.UTF16PtrFromString("SkrepaTunnel")
	hwnd, _, _ := procFindWindowW.Call(0, uintptr(unsafe.Pointer(title)))
	if hwnd != 0 {
		_, _, _ = procPostMessageW.Call(hwnd, wmShowMain, 0, 0)
	}
}

func showAndFocusWindow(hwnd uintptr) {
	if hwnd == 0 {
		return
	}
	iconic, _, _ := procIsIconic.Call(hwnd)
	if iconic != 0 {
		_, _, _ = procShowWindow.Call(hwnd, swRestore)
	} else {
		_, _, _ = procShowWindow.Call(hwnd, swShow)
	}
	_, _, _ = procSetForegroundWindow.Call(hwnd)
}

func formatAdminHelp() string {
	return fmt.Sprintf("Запусти emergency-reset.bat от имени администратора или выполни: SkrepaTunnel.exe --emergency-off")
}
