; SkrepaTunnel Windows x64 Standard Installer (NSIS MUI2)
; Compiled on macOS via: makensis -DVERSION=1.0.0 -DSTAGE_DIR=... -DOUT_FILE=... installer.nsi

Unicode True
ManifestDPIAware true
SetCompressor /SOLID lzma

!include "MUI2.nsh"
!include "x64.nsh"
!include "FileFunc.nsh"

!ifndef VERSION
  !define VERSION "1.0.0"
!endif

!define APP_NAME "SkrepaTunnel"
!define APP_EXE "SkrepaTunnel.exe"
!define APP_PUBLISHER "SkrepaTunnel"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP_NAME}"

Name "${APP_NAME} ${VERSION}"
OutFile "${OUT_FILE}"
InstallDir "$PROGRAMFILES64\${APP_NAME}"
InstallDirRegKey HKLM "${UNINST_KEY}" "InstallLocation"
RequestExecutionLevel admin
ShowInstDetails show
ShowUninstDetails show

; UI Icons & Finish Page
!define MUI_ICON "${STAGE_DIR}\AppIcon.ico"
!define MUI_UNICON "${STAGE_DIR}\AppIcon.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "Запустить ${APP_NAME}"

; Installer Pages
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

; Uninstaller Pages
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_UNPAGE_FINISH

; Language (Russian primary, English fallback)
!insertmacro MUI_LANGUAGE "Russian"
!insertmacro MUI_LANGUAGE "English"

; Version metadata on Setup.exe
VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=${LANG_RUSSIAN} "ProductName" "${APP_NAME}"
VIAddVersionKey /LANG=${LANG_RUSSIAN} "CompanyName" "${APP_PUBLISHER}"
VIAddVersionKey /LANG=${LANG_RUSSIAN} "FileDescription" "Установщик ${APP_NAME}"
VIAddVersionKey /LANG=${LANG_RUSSIAN} "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=${LANG_RUSSIAN} "ProductVersion" "${VERSION}"
VIAddVersionKey /LANG=${LANG_RUSSIAN} "LegalCopyright" "SkrepaTunnel"

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "Для ${APP_NAME} требуется 64-разрядная версия Windows (x64)."
    Abort
  ${EndIf}
  SetRegView 64
  SetShellVarContext all
FunctionEnd

Function un.onInit
  SetRegView 64
  SetShellVarContext all
FunctionEnd

Section "${APP_NAME} (основные файлы)" SecCore
  SectionIn RO

  ; Stop running instances cleanly on upgrade (only sing-box launched with our client-config.json)
  nsExec::ExecToLog 'taskkill /F /IM ${APP_EXE}'
  nsExec::ExecToLog `powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -Command "Get-CimInstance Win32_Process -Filter \"Name='sing-box.exe'\" -ErrorAction SilentlyContinue | Where-Object { $$_.CommandLine -like '*client-config.json*' } | ForEach-Object { Stop-Process -Id $$_.ProcessId -Force -ErrorAction SilentlyContinue }"`
  Sleep 400

  SetOutPath "$INSTDIR"
  File "${STAGE_DIR}\SkrepaTunnel.exe"
  File "${STAGE_DIR}\AppIcon.ico"
  File "${STAGE_DIR}\emergency-reset.bat"
  File "${STAGE_DIR}\README-WINDOWS.txt"

  SetOutPath "$INSTDIR\bin"
  File /r "${STAGE_DIR}\bin\*.*"

  SetOutPath "$INSTDIR\defaults"
  File /r "${STAGE_DIR}\defaults\*.*"

  SetOutPath "$INSTDIR\rulesets"
  File /r "${STAGE_DIR}\rulesets\*.*"

  ; Create Uninstaller
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  ; Register in Windows "Installed apps / Add or Remove Programs"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayName" "${APP_NAME}"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNINST_KEY}" "Publisher" "${APP_PUBLISHER}"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\${APP_EXE},0"
  WriteRegStr HKLM "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${UNINST_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKLM "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKLM "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINST_KEY}" "NoRepair" 1

  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegDWORD HKLM "${UNINST_KEY}" "EstimatedSize" "$0"
SectionEnd

Section /o "Папка и ярлыки в меню «Пуск»" SecStartMenu
  CreateDirectory "$SMPROGRAMS\${APP_NAME}"
  CreateShortCut "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0
  CreateShortCut "$SMPROGRAMS\${APP_NAME}\Восстановить сеть.lnk" "$INSTDIR\emergency-reset.bat"
  CreateShortCut "$SMPROGRAMS\${APP_NAME}\Удалить ${APP_NAME}.lnk" "$INSTDIR\Uninstall.exe"
SectionEnd

Section "Ярлык на рабочем столе" SecDesktop
  CreateShortCut "$DESKTOP\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0
SectionEnd

; Component descriptions
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecCore} "Устанавливает ${APP_NAME}, VPN-ядро sing-box, драйвер Wintun и 21 базу правил маршрутизации."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecStartMenu} "Создать папку ${APP_NAME} в меню «Пуск» (опционально)."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecDesktop} "Создать ярлык ${APP_NAME} на рабочем столе (опционально)."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

Section "Uninstall"
  ; Stop VPN & clear Windows Firewall Kill Switch safely before uninstalling
  nsExec::ExecToLog 'taskkill /F /IM ${APP_EXE}'
  nsExec::ExecToLog `powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -Command "Get-CimInstance Win32_Process -Filter \"Name='sing-box.exe'\" -ErrorAction SilentlyContinue | Where-Object { $$_.CommandLine -like '*client-config.json*' } | ForEach-Object { Stop-Process -Id $$_.ProcessId -Force -ErrorAction SilentlyContinue }"`
  nsExec::ExecToLog 'netsh advfirewall set allprofiles firewallpolicy blockinbound,allowoutbound'
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="SkrepaTunnel-KS-SingBox"'
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="SkrepaTunnel-KS-TUN"'
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="SkrepaTunnel-KS-DHCP"'
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="SkrepaTunnel-KS-LAN-TCP"'
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="SkrepaTunnel-KS-LAN-UDP"'
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="SkrepaTunnel-KS-LAN-ICMPv4"'
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="SkrepaTunnel-KS-LAN-ICMPv6"'
  nsExec::ExecToLog 'netsh advfirewall firewall delete rule name="SkrepaTunnel-KS-Loopback"'
  nsExec::ExecToLog 'ipconfig /flushdns'
  ; Clear Kill Switch state marker for current user so a future reinstall never shows stale KS=ON
  SetShellVarContext current
  Delete "$APPDATA\SkrepaTunnel\killswitch-state.json"
  SetShellVarContext all
  Sleep 400

  ; Remove shortcuts
  Delete "$DESKTOP\${APP_NAME}.lnk"
  RMDir /r "$SMPROGRAMS\${APP_NAME}"

  ; Remove installed files
  RMDir /r "$INSTDIR\bin"
  RMDir /r "$INSTDIR\defaults"
  RMDir /r "$INSTDIR\rulesets"
  Delete "$INSTDIR\SkrepaTunnel.exe"
  Delete "$INSTDIR\AppIcon.ico"
  Delete "$INSTDIR\emergency-reset.bat"
  Delete "$INSTDIR\README-WINDOWS.txt"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"

  ; Remove Add/Remove Programs entry
  DeleteRegKey HKLM "${UNINST_KEY}"
SectionEnd
